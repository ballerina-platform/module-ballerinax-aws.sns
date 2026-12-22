## Overview

[Amazon SNS](https://aws.amazon.com/sns/) (Simple Notification Service) is a fully managed messaging service for both application-to-application (A2A) and application-to-person (A2P) communication. It enables developers to send notifications from their applications to various endpoints, including email, SMS, and mobile push, as well as to other AWS services like SQS, Lambda, and HTTP/S webhooks.

The Amazon SNS connector offers APIs to connect and interact with [Amazon SNS REST API](https://docs.aws.amazon.com/sns/latest/api/welcome.html) endpoints.

### Key Features

- Create, list, and delete topics
- Manage subscriptions and permissions
- Publish messages to topics or directly to endpoints
- Support for SMS and mobile push notifications
- Flexible credential configuration: static keys, AWS credentials file profiles, or the default AWS credential provider chain (EKS Pod Identity, ECS task roles, EC2 instance profiles, environment variables)
- GraalVM compatible for native image builds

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
