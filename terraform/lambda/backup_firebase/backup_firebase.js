// -----------------------------------------------------------------------------
// backup_firebase Lambda
//
// Launches a short-lived EC2 instance that installs firebase-tools, pulls a
// Firebase service-account key from SSM Parameter Store, exports the project's
// Auth users (and optionally the Realtime Database), zips the result, uploads it
// to an encrypted S3 bucket, and terminates itself.
//
// All configuration comes from environment variables (set by Terraform):
//   AWS_REGION, AMI_ID, INSTANCE_TYPE, SUBNET_ID, SECURITY_GROUP,
//   IAM_PROFILE_ARN, BACKUP_BUCKET, FIREBASE_PROJECT, SSM_SA_PARAM, BACKUP_RTDB
// -----------------------------------------------------------------------------
const AWS = require('aws-sdk');

const encodeBase64 = (data) => Buffer.from(data).toString('base64');

exports.handler = (event, context, callback) => {
  AWS.config.update({ region: process.env.AWS_REGION });

  const userData = `#!/bin/bash
set -e
LOG="/var/log/firebase-backup-$(date +%Y%m%dT%H%M%S).log"
exec > >(tee -a "$LOG") 2>&1
echo "Firebase backup started at $(date)"

export ENV_PROJECT="${process.env.FIREBASE_PROJECT}"
export BACKUP_BUCKET="${process.env.BACKUP_BUCKET}"
export SSM_SA_PARAM="${process.env.SSM_SA_PARAM}"
export BACKUP_RTDB="${process.env.BACKUP_RTDB || 'false'}"
export REGION="${process.env.AWS_REGION}"
WORK="/tmp/fb-backup"
mkdir -p "$WORK"

# Install dependencies
curl -fsSL https://deb.nodesource.com/setup_18.x | bash -
apt-get update -y
apt-get install -y nodejs zip unzip jq awscli
npm i -g firebase-tools

# Fetch the Firebase service-account key from SSM (SecureString)
aws ssm get-parameter --name "$SSM_SA_PARAM" --region "$REGION" --with-decryption \
  | jq -r .Parameter.Value > "$WORK/service-account.json"
export GOOGLE_APPLICATION_CREDENTIALS="$WORK/service-account.json"

# Run the backup
STAMP="$(date +%Y%m%d_%H%M%S)"
NAME="$ENV_PROJECT-$STAMP"
mkdir -p "$WORK/$NAME"
# --project is passed per-command, so no Firebase project directory is needed.
firebase auth:export "$WORK/$NAME/auth-users.json" --format=JSON --project "$ENV_PROJECT"
if [ "$BACKUP_RTDB" = "true" ]; then
  firebase database:get / --project "$ENV_PROJECT" --output "$WORK/$NAME/rtdb.json"
fi
( cd "$WORK" && zip -rX "$NAME.zip" "$NAME" )

# Upload artifact + log to S3, then shut down (instance terminates on shutdown)
aws s3 cp "$WORK/$NAME.zip" "s3://$BACKUP_BUCKET/"
aws s3 cp "$LOG" "s3://$BACKUP_BUCKET/logs/$(basename "$LOG")"
echo "Firebase backup finished at $(date)"
shutdown -h now
`;

  const params = {
    ImageId: process.env.AMI_ID,
    InstanceType: process.env.INSTANCE_TYPE,
    SubnetId: process.env.SUBNET_ID,
    SecurityGroupIds: [process.env.SECURITY_GROUP],
    MinCount: 1,
    MaxCount: 1,
    InstanceInitiatedShutdownBehavior: 'terminate',
    IamInstanceProfile: { Arn: process.env.IAM_PROFILE_ARN },
    TagSpecifications: [{
      ResourceType: 'instance',
      Tags: [
        { Key: 'Name', Value: `firebase-backup-${new Date().toISOString()}` },
        { Key: 'FirebaseProject', Value: process.env.FIREBASE_PROJECT },
      ],
    }],
    UserData: encodeBase64(userData),
  };

  const ec2 = new AWS.EC2({ apiVersion: '2016-11-15' });
  ec2.runInstances(params, (err, data) => {
    if (err) {
      console.error(err, err.stack);
      return callback(null, { success: false, error: String(err) });
    }
    const instanceId = data.Instances[0].InstanceId;
    console.log('Launched backup instance', instanceId);
    return callback(null, { success: true, instanceId });
  });
};
