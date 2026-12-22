// Copyright (c) 2026, WSO2 LLC. (http://www.wso2.com).
//
// WSO2 LLC. licenses this file to you under the Apache License,
// Version 2.0 (the "License"); you may not use this file except
// in compliance with the License.
// You may obtain a copy of the License at
//
// http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing,
// software distributed under the License is distributed on an
// "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
// KIND, either express or implied.  See the License for the
// specific language governing permissions and limitations
// under the License.

// Tests of the HTTP settings that the connector also applies to its credential provider. They need no AWS account.

import ballerina/http;
import ballerina/test;
import ballerinax/aws;
import ballerinax/aws.auth;

const CLIENT_SETTINGS_GROUP = "client-settings";

// A mock STS that doubles as a forward proxy: a forward proxy receives the absolute URI of its target as the request
// path, so a request for an unresolvable STS host only reaches it when the provider really goes through the proxy.
const MOCK_PROXY_AND_STS_PORT = 9197;
const UNRESOLVABLE_STS_ENDPOINT = "http://sts.proxied.invalid";
const DIRECT_STS_ENDPOINT = "http://localhost:9197";
const MOCK_ACCESS_KEY_ID = "ASIAMOCKSTS";

listener http:Listener mockProxyAndStsListener = new (MOCK_PROXY_AND_STS_PORT);

service / on mockProxyAndStsListener {
    resource function post [string... path](http:Request req) returns http:Response|error {
        map<string> params = check req.getFormParams();
        string action = params["Action"] ?: "";
        http:Response res = new;
        res.setTextPayload(string `<${action}Response xmlns="https://sts.amazonaws.com/doc/2011-06-15/">
  <${action}Result>
    <Credentials>
      <AccessKeyId>${MOCK_ACCESS_KEY_ID}</AccessKeyId>
      <SecretAccessKey>mockSecretAccessKey</SecretAccessKey>
      <SessionToken>mockSessionToken</SessionToken>
      <Expiration>2099-01-01T00:00:00Z</Expiration>
    </Credentials>
  </${action}Result>
  <ResponseMetadata><RequestId>mock-request</RequestId></ResponseMetadata>
</${action}Response>`, "text/xml");
        return res;
    }
}

isolated function staticAuthConfig() returns auth:StaticAuthConfig => {accessKeyId: "dummyKeyId", secretAccessKey: "dummySecret"};

isolated function assumeRoleAuthConfig(string stsEndpoint) returns auth:AssumeRoleConfig => {
    roleArn: "arn:aws:iam::111111111111:role/test-role",
    stsEndpoint: {customEndpoint: stsEndpoint},
    sourceCredentials: staticAuthConfig()
};

// ---- the mapping of the http settings to aws:ClientConfig ----

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testUnsetSettingsStayUnset() {
    aws:ClientConfig clientConfig = toAwsClientConfig({auth: staticAuthConfig()});
    // The defaults of the connector (a timeout of 30 seconds) are not passed on: the provider keeps its own
    test:assertEquals(clientConfig, <aws:ClientConfig>{});
    test:assertTrue(clientConfig?.proxy is ());
    test:assertTrue(clientConfig?.secureSocket is ());
    test:assertTrue(clientConfig?.retryConfig is ());
    test:assertTrue(clientConfig?.poolConfig is ());
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testProxyIsMapped() {
    aws:ClientConfig clientConfig = toAwsClientConfig({
        auth: staticAuthConfig(),
        proxy: {host: "proxy.internal", port: 3128, userName: "proxyUser", password: "proxyPassword"}
    });
    test:assertEquals(clientConfig?.proxy,
        <aws:ProxyConfig>{host: "proxy.internal", port: 3128, userName: "proxyUser", password: "proxyPassword"});
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testProxyWithoutCredentialsLeavesThemUnset() {
    aws:ClientConfig clientConfig = toAwsClientConfig({
        auth: staticAuthConfig(),
        proxy: {host: "proxy.internal", port: 3128}
    });
    aws:ProxyConfig? proxy = clientConfig?.proxy;
    test:assertEquals(proxy, <aws:ProxyConfig>{host: "proxy.internal", port: 3128});
    test:assertTrue(proxy is aws:ProxyConfig && !proxy.hasKey("userName") && !proxy.hasKey("password"));
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testSecureSocketIsMappedAndHttpOnlyFieldsAreDropped() {
    aws:ClientConfig clientConfig = toAwsClientConfig({
        auth: staticAuthConfig(),
        secureSocket: {
            enable: false,
            cert: "/etc/ssl/private-ca.pem",
            key: {certFile: "/etc/ssl/client.pem", keyFile: "/etc/ssl/client-key.pem", keyPassword: "keyPassword"},
            verifyHostName: false,
            // The fields below exist only on http:ClientSecureSocket
            protocol: {name: http:TLS, versions: ["TLSv1.2"]},
            certValidation: {'type: http:OCSP_STAPLING, cacheSize: 10, cacheValidityPeriod: 60},
            ciphers: ["TLS_ECDHE_RSA_WITH_AES_128_GCM_SHA256"],
            shareSession: false,
            handshakeTimeout: 10,
            sessionTimeout: 20
        }
    });
    test:assertEquals(clientConfig?.secureSocket, <aws:ClientSecureSocket>{
        enable: false,
        cert: "/etc/ssl/private-ca.pem",
        key: {certFile: "/etc/ssl/client.pem", keyFile: "/etc/ssl/client-key.pem", keyPassword: "keyPassword"},
        verifyHostName: false
    });
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testSecureSocketTrustStoreAndKeyStoreAreMapped() {
    aws:ClientConfig clientConfig = toAwsClientConfig({
        auth: staticAuthConfig(),
        secureSocket: {
            cert: {path: "/etc/ssl/trust.p12", password: "trustPassword"},
            key: {path: "/etc/ssl/key.p12", password: "keyStorePassword"}
        }
    });
    test:assertEquals(clientConfig?.secureSocket, <aws:ClientSecureSocket>{
        enable: true,
        cert: {path: "/etc/ssl/trust.p12", password: "trustPassword"},
        key: {path: "/etc/ssl/key.p12", password: "keyStorePassword"},
        verifyHostName: true
    });
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testSecureSocketWithoutCertAndKeyLeavesThemUnset() {
    aws:ClientConfig clientConfig = toAwsClientConfig({auth: staticAuthConfig(), secureSocket: {}});
    aws:ClientSecureSocket? secureSocket = clientConfig?.secureSocket;
    test:assertEquals(secureSocket, <aws:ClientSecureSocket>{enable: true, verifyHostName: true});
    test:assertTrue(secureSocket is aws:ClientSecureSocket && !secureSocket.hasKey("cert") && !secureSocket.hasKey("key"));
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testCertKeyWithoutPasswordLeavesPasswordUnset() {
    aws:ClientConfig clientConfig = toAwsClientConfig({
        auth: staticAuthConfig(),
        secureSocket: {key: {certFile: "/etc/ssl/client.pem", keyFile: "/etc/ssl/client-key.pem"}}
    });
    test:assertEquals(clientConfig?.secureSocket?.key,
        <aws:CertKey>{certFile: "/etc/ssl/client.pem", keyFile: "/etc/ssl/client-key.pem"});
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testTimeoutIsMapped() {
    test:assertEquals(toAwsClientConfig({auth: staticAuthConfig(), timeout: 12.5}).timeout, 12.5d);
    test:assertEquals(toAwsClientConfig({auth: staticAuthConfig(), timeout: 0.001}).timeout, 0.001d);
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testDefaultTimeoutIsNotPassedOn() {
    test:assertTrue(toAwsClientConfig({auth: staticAuthConfig(), timeout: 30}).timeout is ());
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testTimeoutWithoutMeaningForProviderIsDropped() {
    // For http:Client, a timeout that is not positive means "no timeout". aws:ClientConfig rejects it
    test:assertTrue(toAwsClientConfig({auth: staticAuthConfig(), timeout: 0}).timeout is ());
    test:assertTrue(toAwsClientConfig({auth: staticAuthConfig(), timeout: -1}).timeout is ());
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testRetryConfigIsMapped() {
    aws:ClientConfig clientConfig = toAwsClientConfig({
        auth: staticAuthConfig(),
        retryConfig: {count: 3, interval: 2, backOffFactor: 3.0, maxWaitInterval: 20, statusCodes: [429, 503]}
    });
    // backOffFactor has no counterpart in aws:RetryConfig
    test:assertEquals(clientConfig?.retryConfig,
        <aws:RetryConfig>{count: 3, interval: 2d, maxWaitInterval: 20d, statusCodes: [429, 503]});
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testRetryConfigWithOnlyCountLeavesTheRestUnset() {
    aws:ClientConfig clientConfig = toAwsClientConfig({auth: staticAuthConfig(), retryConfig: {count: 2}});
    aws:RetryConfig? retryConfig = clientConfig?.retryConfig;
    test:assertEquals(retryConfig, <aws:RetryConfig>{count: 2});
    test:assertTrue(retryConfig is aws:RetryConfig && !retryConfig.hasKey("interval")
        && !retryConfig.hasKey("maxWaitInterval") && !retryConfig.hasKey("statusCodes"));
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testPoolConfigIsMapped() {
    aws:ClientConfig clientConfig = toAwsClientConfig({
        auth: staticAuthConfig(),
        poolConfig: {maxActiveConnections: 7, waitTime: 5, minEvictableIdleTime: 60}
    });
    test:assertEquals(clientConfig?.poolConfig,
        <aws:PoolConfig>{maxActiveConnections: 7, waitTime: 5d, minEvictableIdleTime: 60d});
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testPoolConfigWithUnlimitedSizeLeavesSizeUnset() {
    http:PoolConfiguration poolConfig = {};
    aws:ClientConfig clientConfig = toAwsClientConfig({auth: staticAuthConfig(), poolConfig});
    aws:PoolConfig? awsPool = clientConfig?.poolConfig;
    // The size of an http:Client pool is unlimited by default (-1), which the provider cannot express. The other
    // defaults are not passed on either
    test:assertEquals(awsPool, <aws:PoolConfig>{});
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testRetryCountAboveTheMaximumIsLowered() {
    aws:ClientConfig clientConfig = toAwsClientConfig({auth: staticAuthConfig(), retryConfig: {count: 101}});
    test:assertEquals(clientConfig?.retryConfig, <aws:RetryConfig>{count: 100});
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testNegativeRetryCountDropsTheRetryConfig() {
    aws:ClientConfig clientConfig = toAwsClientConfig({
        auth: staticAuthConfig(),
        retryConfig: {count: -1, interval: 2, maxWaitInterval: 20}
    });
    test:assertTrue(clientConfig?.retryConfig is ());
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testMaxWaitIntervalBelowIntervalIsRaisedToTheInterval() {
    aws:ClientConfig clientConfig = toAwsClientConfig({
        auth: staticAuthConfig(),
        retryConfig: {count: 1, interval: 5, maxWaitInterval: 1}
    });
    test:assertEquals(clientConfig?.retryConfig, <aws:RetryConfig>{count: 1, interval: 5d, maxWaitInterval: 5d});
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testSettingsOfTheHttpClientOnlyAreNotCarriedOver() {
    aws:ClientConfig clientConfig = toAwsClientConfig({
        auth: staticAuthConfig(),
        httpVersion: http:HTTP_1_1,
        followRedirects: {enabled: true},
        circuitBreaker: {rollingWindow: {timeWindow: 10, bucketSize: 2}, failureThreshold: 0.5, resetTime: 5},
        compression: http:COMPRESSION_NEVER
    });
    test:assertEquals(clientConfig, <aws:ClientConfig>{});
}

// ---- the initialization of the client with the settings ----

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testInitWithAssumeRoleAndAllSettings() returns error? {
    Client snsClient = check new ({
        auth: assumeRoleAuthConfig(DIRECT_STS_ENDPOINT),
        region: aws:US_EAST_1,
        proxy: {host: "localhost", port: MOCK_PROXY_AND_STS_PORT},
        secureSocket: {verifyHostName: true},
        timeout: 5,
        retryConfig: {count: 2, interval: 0.01, maxWaitInterval: 0.1, statusCodes: [429]},
        poolConfig: {maxActiveConnections: 5, waitTime: 2, minEvictableIdleTime: 30}
    });
    check snsClient.close();
}

function retryConfigsOutsideTheProviderLimits() returns map<[http:RetryConfig]> => {
    "count above the maximum": [{count: 101}],
    "negative count": [{count: -1}],
    "max wait interval below the interval": [{count: 1, interval: 5, maxWaitInterval: 1}]
};

// http:Client accepts these values, so the credential provider must not make the init fail
@test:Config {groups: [CLIENT_SETTINGS_GROUP], dataProvider: retryConfigsOutsideTheProviderLimits}
isolated function testInitSucceedsWithRetryConfigsOutsideTheProviderLimits(http:RetryConfig retryConfig)
        returns error? {
    Client snsClient = check new ({auth: assumeRoleAuthConfig(DIRECT_STS_ENDPOINT), retryConfig});
    check snsClient.close();
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testInitSucceedsWithCertAndDisabledValidation() returns error? {
    Client snsClient = check new ({
        auth: assumeRoleAuthConfig(DIRECT_STS_ENDPOINT),
        secureSocket: {enable: false, cert: "tests/resources/private-ca.pem"}
    });
    check snsClient.close();
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testInitFailsForAnInvalidProxyPort() {
    Client|error snsClient = new ({
        auth: assumeRoleAuthConfig(DIRECT_STS_ENDPOINT),
        proxy: {host: "localhost", port: 70000}
    });
    test:assertTrue(snsClient is error);
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testProxyPasswordWithoutUserNameIsDropped() {
    aws:ClientConfig clientConfig = toAwsClientConfig({
        auth: staticAuthConfig(),
        proxy: {host: "proxy.internal", port: 3128, password: "proxyPassword"}
    });
    test:assertEquals(clientConfig?.proxy, <aws:ProxyConfig>{host: "proxy.internal", port: 3128});
}

function retryConfigsThatKeepTheProviderDefaults() returns map<[http:RetryConfig]> => {
    "zero count": [{count: 0, interval: 2}],
    "default count": [{interval: 2, maxWaitInterval: 10}],
    "empty": [{}]
};

@test:Config {groups: [CLIENT_SETTINGS_GROUP], dataProvider: retryConfigsThatKeepTheProviderDefaults}
isolated function testRetryConfigWithoutRetriesKeepsTheProviderDefaults(http:RetryConfig retryConfig) {
    test:assertTrue(toAwsClientConfig({auth: staticAuthConfig(), retryConfig}).retryConfig is ());
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testStatusCodesOutsideTheHttpRangeAreDropped() {
    aws:RetryConfig? mixed = toAwsClientConfig({
        auth: staticAuthConfig(),
        retryConfig: {count: 2, statusCodes: [42, 429, 600, 503]}
    }).retryConfig;
    test:assertEquals(mixed, <aws:RetryConfig>{count: 2, statusCodes: [429, 503]});
    aws:RetryConfig? invalidOnly = toAwsClientConfig({
        auth: staticAuthConfig(),
        retryConfig: {count: 2, statusCodes: [0, 1000]}
    }).retryConfig;
    test:assertTrue(invalidOnly is aws:RetryConfig && !invalidOnly.hasKey("statusCodes"));
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testOnlyProvidersThatCallAwsUseTheClientSettings() {
    test:assertTrue(usesClientSettings(assumeRoleAuthConfig(DIRECT_STS_ENDPOINT)));
    test:assertTrue(usesClientSettings(<auth:WebIdentityConfig>{roleArn: "arn:aws:iam::000000000000:role/r",
        webIdentityTokenFile: "token"}));
    test:assertFalse(usesClientSettings(staticAuthConfig()));
    test:assertFalse(usesClientSettings(auth:DEFAULT_CREDENTIALS));
    test:assertFalse(usesClientSettings(<auth:ProfileAuthConfig>{}));
}

// With static keys the provider gets no client settings, so values that only aws:ClientConfig rejects cannot make
// the client fail to initialize
@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testStaticAuthInitIgnoresTheProviderLimits() returns error? {
    Client snsClient = check new ({
        auth: staticAuthConfig(),
        proxy: {host: "localhost", port: MOCK_PROXY_AND_STS_PORT, password: "proxyPassword"},
        retryConfig: {count: 2, statusCodes: [700]}
    });
    check snsClient.close();
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testRetryIntervalsBelowANanosecondAreDropped() {
    aws:RetryConfig? tiny = toAwsClientConfig({
        auth: staticAuthConfig(),
        retryConfig: {count: 1, interval: 0.0000000001, maxWaitInterval: 0.0000000004}
    }).retryConfig;
    test:assertEquals(tiny, <aws:RetryConfig>{count: 1});
    aws:RetryConfig? small = toAwsClientConfig({
        auth: staticAuthConfig(),
        retryConfig: {count: 1, interval: 0.0001}
    }).retryConfig;
    test:assertEquals(small, <aws:RetryConfig>{count: 1, interval: 0.0001d});
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testInitSucceedsWithARetryIntervalBelowANanosecond() returns error? {
    Client snsClient = check new ({
        auth: assumeRoleAuthConfig(DIRECT_STS_ENDPOINT),
        retryConfig: {count: 1, interval: 0.0000000001}
    });
    check snsClient.close();
}

// Proxy credentials turn on preemptive basic auth, whose header the provider's HTTP client encodes with
// commons-codec, which ballerinax/aws bundles: without it this fails with a NoClassDefFoundError
@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testAssumeRoleCallGoesThroughTheProxyWithCredentials() returns error? {
    Client snsClient = check new ({
        auth: assumeRoleAuthConfig(UNRESOLVABLE_STS_ENDPOINT),
        proxy: {host: "localhost", port: MOCK_PROXY_AND_STS_PORT, userName: "proxyuser", password: "changeme"}
    });
    auth:Credentials credentials = check snsClient.credentialProvider.getCredentials();
    test:assertEquals(credentials.accessKeyId, MOCK_ACCESS_KEY_ID);
    check snsClient.close();
}

// ---- the credential provider reaches STS through the proxy of the connector ----

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testAssumeRoleCallGoesThroughTheProxy() returns error? {
    Client snsClient = check new ({
        auth: assumeRoleAuthConfig(UNRESOLVABLE_STS_ENDPOINT),
        proxy: {host: "localhost", port: MOCK_PROXY_AND_STS_PORT}
    });
    auth:Credentials credentials = check snsClient.credentialProvider.getCredentials();
    test:assertEquals(credentials.accessKeyId, MOCK_ACCESS_KEY_ID);
    test:assertEquals(credentials.sessionToken, "mockSessionToken");
    check snsClient.close();
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testAssumeRoleCallFailsWithoutTheProxy() returns error? {
    // The same STS host cannot be resolved when no proxy is configured: the proxy is what makes the call work
    Client snsClient = check new ({
        auth: assumeRoleAuthConfig(UNRESOLVABLE_STS_ENDPOINT),
        retryConfig: {count: 0}
    });
    auth:Credentials|auth:CredentialResolutionError result = snsClient.credentialProvider.getCredentials();
    test:assertTrue(result is auth:CredentialResolutionError);
    check snsClient.close();
}

// ---- credentialProviderConfig: the credential provider's own settings ----

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testCredentialProviderConfigProxyIsUsedForSts() returns error? {
    // Only the credential provider gets the proxy
    Client cpcClient = check new ({
        auth: assumeRoleAuthConfig(UNRESOLVABLE_STS_ENDPOINT),
        credentialProviderConfig: {proxy: {host: "localhost", port: MOCK_PROXY_AND_STS_PORT}}
    });
    auth:Credentials credentials = check cpcClient.credentialProvider.getCredentials();
    test:assertEquals(credentials.accessKeyId, MOCK_ACCESS_KEY_ID);
    check cpcClient.close();
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testCredentialProviderConfigReplacesTheConnectionSettings() returns error? {
    // Used as given: the connection's proxy is not carried over, so the STS host cannot be reached
    Client cpcClient = check new ({
        auth: assumeRoleAuthConfig(UNRESOLVABLE_STS_ENDPOINT),
        proxy: {host: "localhost", port: MOCK_PROXY_AND_STS_PORT},
        credentialProviderConfig: {retryConfig: {count: 0}}
    });
    auth:Credentials|auth:CredentialResolutionError result = cpcClient.credentialProvider.getCredentials();
    test:assertTrue(result is auth:CredentialResolutionError);
    check cpcClient.close();
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testInvalidCredentialProviderConfigFailsAtInit() {
    Client|error result = new ({
        auth: assumeRoleAuthConfig(DIRECT_STS_ENDPOINT),
        credentialProviderConfig: {timeout: 0}
    });
    test:assertTrue(result is error, "an invalid credentialProviderConfig must fail at init");
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testInvalidCredentialProviderConfigFailsAtInitForStaticCredentials() {
    // Static credentials make no STS calls and do not use the override, but it is still validated, as in aws.s3
    Client|error result = new ({auth: staticAuthConfig(), credentialProviderConfig: {timeout: 0}});
    test:assertTrue(result is error, "an invalid credentialProviderConfig must fail at init for any auth option");
}

@test:Config {groups: [CLIENT_SETTINGS_GROUP]}
isolated function testValidCredentialProviderConfigWithStaticCredentials() returns error? {
    Client cpcClient = check new ({auth: staticAuthConfig(), credentialProviderConfig: {timeout: 10}});
    check cpcClient.close();
}
