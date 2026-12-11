## Prerequisites for Running Tests

Before running the tests, ensure you have the following prerequisites in place, including an AWS account and the necessary authentication credentials. You can set up these credentials either in a `Config.toml` file within the tests directory or as environment variables.

### Using a Config.toml File

Create a `Config.toml` file in the tests directory and include your authentication credentials and tokens for the authorized user:

```toml
accessKeyId = "<your-access-key-id>"
secretAccessKey = "<your-secret-access-key"
region = "<aws-instance-region>"
testIamRole = "<test-iam-role>"
testAwsAccountId = "<aws-account-id>"
admClientId = "<adm-client-id>" #used for platform application tests
admClientSecret = "<adm-client-secret>" #used for platform application tests
```

### Using Environment Variables

Alternatively, you can set your authentication credentials as environment variables:
```bash
export ACCESS_KEY_ID="<your-access-key-id>"
export SECRET_ACCESS_KEY="<your-secret-access-key>"
export REGION="<aws-instance-region>"
export TEST_IAM_ROLE="<test-iam-role>"
export AWS_ACCOUNT_ID="<aws-account-id>"
export ADM_CLIENT_ID="<adm-client-id>" #used for platform application tests
export ADM_CLIENT_SECRET="<adm-client-secret>" #used for platform application tests
```

### Running only the tests that need no AWS account

The tests of the `client-settings` group need no AWS account. Set `ACCESS_KEY_ID`, `SECRET_ACCESS_KEY` and `REGION` to dummy values (anything that does not start with `AKIA` or `ASIA`, which skips the AWS setup of the suite) and run `bal test --groups client-settings`. The package bundles `commons-codec` from `ballerina/lib`, which Gradle fills, so run `./gradlew build -x test` once in a fresh checkout before running `bal` directly. Skip the tests there: the full suite needs a real AWS account, and its setup deletes the existing topics, platform applications and subscriptions of the account in the configured region.
