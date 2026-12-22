# Ballerina Amazon SNS Connector

[![Build](https://github.com/ballerina-platform/module-ballerinax-aws.sns/actions/workflows/ci.yml/badge.svg)](https://github.com/ballerina-platform/module-ballerinax-aws.sns/actions/workflows/ci.yml)
[![codecov](https://codecov.io/gh/ballerina-platform/module-ballerinax-aws.sns/branch/main/graph/badge.svg)](https://codecov.io/gh/ballerina-platform/module-ballerinax-aws.sns)
[![GitHub Last Commit](https://img.shields.io/github/last-commit/ballerina-platform/module-ballerinax-aws.sns.svg)](https://github.com/ballerina-platform/module-ballerinax-aws.sns/commits/master)
[![GraalVM Check](https://github.com/ballerina-platform/module-ballerinax-aws.sns/actions/workflows/build-with-bal-test-graalvm.yml/badge.svg)](https://github.com/ballerina-platform/module-ballerinax-aws.sns/actions/workflows/build-with-bal-test-graalvm.yml)
[![License](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](https://opensource.org/licenses/Apache-2.0)

[Amazon SNS](https://aws.amazon.com/sns/) is a message notification service provided by Amazon.com Inc., enabling users to publish messages to topics, which are then delivered to subscribing endpoints or clients.

## Overview

The `ballerinax/aws.sns` package offers APIs to connect and interact with [AWS SNS API](https://docs.aws.amazon.com/sns/latest/api/welcome.html) endpoints.

## Setup guide

### Obtain IAM user credentials

To create an IAM user and generate an access key, follow the [obtaining IAM user credentials](https://central.ballerina.io/ballerinax/aws/latest#obtaining-iam-user-credentials) guide.

Attach the SNS permissions your application needs to the user — the AWS managed `AmazonSNSFullAccess` policy grants full access, or scope a custom policy to only the SNS actions you call (for example, `sns:CreateTopic`, `sns:Publish`, and `sns:Subscribe`).

## Quickstart

To use the `aws.sns` connector in your Ballerina project, modify the `.bal` file as follows:

### Step 1: Import the connector

Import the `ballerinax/aws` and `ballerinax/aws.sns` packages into your Ballerina project.
```ballerina
import ballerinax/aws;
import ballerinax/aws.auth;
import ballerinax/aws.sns;
```

### Step 2: Instantiate a new connector

Create a new `sns:Client` by providing the region and authentication configurations.

```ballerina
sns:Client snsClient = check new ({
   auth: {
      accessKeyId: "<AWS_ACCESS_KEY_ID>",
      secretAccessKey: "<AWS_SECRET_ACCESS_KEY>"
   },
   region: aws:US_EAST_1
});
```

### Step 3: Invoke the connector operation

Now, utilize the available connector operations.

```ballerina
string topicArn = check snsClient->createTopic("FirstTopic");
```

### Step 4: Run the Ballerina application

Use the following command to compile and run the Ballerina program.

```bash
bal run
```

### Alternative authentication methods

#### Profile-based authentication

You can use AWS profile-based authentication as an alternative to static credentials.

```ballerina
sns:Client snsClient = check new ({
   auth: {
      profileName: "<PROFILE_NAME>",
      credentialsFilePath: "~/.aws/credentials"
   },
   region: aws:US_EAST_1
});
```

#### Default credential provider chain

The standard default credential provider chain, trying each of the following in order and taking the first source that yields credentials:

1. Environment variables (`AWS_ACCESS_KEY_ID`/`AWS_SECRET_ACCESS_KEY`, and `AWS_WEB_IDENTITY_TOKEN_FILE` if set)
2. The shared config/credentials file's active profile (`AWS_PROFILE`, or `default` if unset) — which may itself resolve via SSO, an external process, or a chained `AssumeRole` call, depending on that profile's configuration
3. Container credentials (ECS/EKS)
4. EC2 instance profile (IMDS)

This is the recommended option when the application runs on AWS infrastructure, since no long-lived credentials need to be stored with the application.

```ballerina
sns:Client snsClient = check new ({
   auth: auth:DEFAULT_CREDENTIALS,
   region: aws:US_EAST_1
});
```

> **Note:** Beyond the three options above, the `auth` field also accepts `auth:AssumeRoleConfig` (STS assume-role), `auth:WebIdentityConfig` (web identity / OIDC), `auth:SsoAuthConfig` (IAM Identity Center), and `auth:ProcessAuthConfig` (external credential process). See the [`Ballerina AWS`](https://central.ballerina.io/ballerinax/aws/latest) documentation for details.

### Proxy, TLS, timeout, retry and pool settings

The `proxy`, `secureSocket`, `timeout`, `retryConfig` and `poolConfig` fields of `ConnectionConfig` apply to the connector's own HTTP client. With `auth:AssumeRoleConfig`, `auth:WebIdentityConfig` or `auth:SsoAuthConfig`, they also apply, unless `credentialProviderConfig` is set, to the credential provider, which makes its own HTTP calls to STS or IAM Identity Center. Other `auth` options, including `auth:DEFAULT_CREDENTIALS`, make no calls with these settings. For example, behind a TLS-inspecting proxy:

```ballerina
sns:Client amazonSNSClient = check new ({
    auth: {
        roleArn: "<ROLE_ARN>",
        sourceCredentials: auth:DEFAULT_CREDENTIALS
    },
    region: aws:US_EAST_1,
    proxy: {host: "proxy.internal", port: 3128},
    secureSocket: {cert: "/etc/ssl/private-ca.pem"}
});
```

The `secureSocket` fields `enable`, `cert`, `key` and `verifyHostName`, the `retryConfig` fields `count`, `interval`, `maxWaitInterval` and `statusCodes`, and the `poolConfig` fields `maxActiveConnections`, `waitTime` and `minEvictableIdleTime` carry over. `secureSocket.protocol`, `certValidation`, `ciphers`, `shareSession`, `handshakeTimeout`, `sessionTimeout` and `retryConfig.backOffFactor` apply only to the connector's HTTP client, and so do all other HTTP fields. Only non-default values are passed on: a `timeout` of 30, the default pool `waitTime` and `minEvictableIdleTime`, a timeout, wait time or idle time below 0.001 seconds, an unlimited pool and a retry `interval` or `maxWaitInterval` below one nanosecond are left unset, so the credential provider keeps its defaults. A `retryConfig.count` above 100 is lowered to 100 for the provider, a `count` of 0 or below drops its retry settings (so it keeps its default retries), status codes outside 100 to 599 are dropped, a proxy `password` without a `userName` is not passed on, and a positive `maxWaitInterval` below the `interval` is raised to it. For the provider, `statusCodes` are retried in addition to the AWS SDK's default retryable errors, while the connector's HTTP client retries only the listed codes. The provider reads `secureSocket.key.keyFile` only in PKCS#8 format; convert an older PKCS#1 key with `openssl pkcs8 -topk8`. An invalid proxy port or a missing certificate file still fails the initialization.

To give the credential provider other settings than the connector's HTTP client, set `credentialProviderConfig` (an `aws:ClientConfig`, with `ballerinax/aws` types such as `aws:ProxyConfig`). When it is set, the credential provider uses it as given instead of the settings above, with no field-by-field merge: a field left out gets the AWS SDK default, and `{}` means no proxy, TLS or other overrides. Use it when the STS or IAM Identity Center calls need another route, CA or timeout than SNS, for example STS through a VPC endpoint while SNS goes through a proxy. It is validated at init for every `auth` option, so an invalid value fails the initialization, but only the three options above use it.

Setting `secureSocket.enable` to `false` turns off all certificate checks, and setting `secureSocket.verifyHostName` to `false` skips only the host name check (the certificate must still be trusted). Use them only for local development and testing.

## Examples

The `sns` connector provides practical examples illustrating usage in various scenarios. Explore these [examples](https://github.com/ballerina-platform/module-ballerinax-aws.sns/tree/master/examples).

1. [Football scores](https://github.com/ballerina-platform/module-ballerinax-aws.sns/tree/master/examples/football-scores)
   This example shows how to use SNS to implement an application to subscribe to receive football game scores.

2. [Weather alert service](https://github.com/ballerina-platform/module-ballerinax-aws.sns/tree/master/examples/weather-alert)
   This example shows how to use SNS to send weather alerts for multiple cities. Users can subscribe to different cities to receive alerts for their city only.

3. [Pod Identity / default credentials](https://github.com/ballerina-platform/module-ballerinax-aws.sns/tree/master/examples/pod-identity)
   This example shows how to use `DEFAULT_CREDENTIALS` to run the connector without explicit credentials — works with EKS Pod Identity, ECS task roles, EC2 instance profiles, and AWS environment variables.

## Issues and projects

The **Issues** and **Projects** tabs are disabled for this repository as this is part of the Ballerina library. To report bugs, request new features, start new discussions, view project boards, etc., visit the Ballerina library [parent repository](https://github.com/ballerina-platform/ballerina-library).

This repository only contains the source code for the package.

## Building from the source

### Prerequisites

1. Download and install Java SE Development Kit (JDK) version 21. You can download it from either of the following sources:

    - [Oracle JDK](https://www.oracle.com/java/technologies/downloads/)
    - [OpenJDK](https://adoptium.net/)

   > **Note:** After installation, remember to set the `JAVA_HOME` environment variable to the directory where JDK was installed.

2. Download and install [Ballerina Swan Lake](https://ballerina.io/).

3. Download and install [Docker](https://www.docker.com/get-started).

   > **Note**: Ensure that the Docker daemon is running before executing any tests.

4. Generate a Github access token with read package permissions, then set the following `env` variables:

    ```bash
   export packageUser=<Your GitHub Username>
   export packagePAT=<GitHub Personal Access Token>
    ```

### Build options

Execute the commands below to build from the source.

1. To build the package:

   ```bash
   ./gradlew clean build
   ```

2. To run the tests:

   ```bash
   ./gradlew clean test
   ```

3. To build the without the tests:

   ```bash
   ./gradlew clean build -x test
   ```

4. To debug package with a remote debugger:

   ```bash
   ./gradlew clean build -Pdebug=<port>
   ```

5. To debug with Ballerina language:

   ```bash
   ./gradlew clean build -PbalJavaDebug=<port>
   ```

6. Publish the generated artifacts to the local Ballerina central repository:

   ```bash
   ./gradlew clean build -PpublishToLocalCentral=true
   ```

7. Publish the generated artifacts to the Ballerina central repository:

   ```bash
   ./gradlew clean build -PpublishToCentral=true
   ```

## Contributing to Ballerina

As an open source project, Ballerina welcomes contributions from the community.

For more information, go to the [contribution guidelines](https://github.com/ballerina-platform/ballerina-lang/blob/master/CONTRIBUTING.md).

## Code of conduct

All contributors are encouraged to read the [Ballerina Code of Conduct](https://ballerina.io/code-of-conduct).

## Useful links

* For more information go to the [`aws.sns` package](https://lib.ballerina.io/ballerinax/aws.sns/latest).
* For example demonstrations of the usage, go to [Ballerina By Examples](https://ballerina.io/learn/by-example/).
* Chat live with us via our [Discord server](https://discord.gg/ballerinalang).
* Post all technical questions on Stack Overflow with the [#ballerina](https://stackoverflow.com/questions/tagged/ballerina) tag.
