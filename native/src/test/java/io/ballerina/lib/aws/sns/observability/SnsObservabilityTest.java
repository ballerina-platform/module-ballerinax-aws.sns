/*
 * Copyright (c) 2026, WSO2 LLC. (http://www.wso2.org).
 *
 * WSO2 LLC. licenses this file to you under the Apache License,
 * Version 2.0 (the "License"); you may not use this file except
 * in compliance with the License.
 * You may obtain a copy of the License at
 *
 *    http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing,
 * software distributed under the License is distributed on an
 * "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
 * KIND, either express or implied. See the License for the
 * specific language governing permissions and limitations
 * under the License.
 */

package io.ballerina.lib.aws.sns.observability;

import io.ballerina.runtime.api.creators.TypeCreator;
import io.ballerina.runtime.api.creators.ValueCreator;
import io.ballerina.runtime.api.types.PredefinedTypes;
import io.ballerina.runtime.api.utils.StringUtils;
import io.ballerina.runtime.api.values.BMap;
import io.ballerina.runtime.api.values.BString;
import io.ballerina.runtime.observability.ObserverContext;
import io.ballerina.runtime.observability.metrics.Tag;
import org.testng.Assert;
import org.testng.annotations.Test;

import java.util.HashMap;
import java.util.Map;

import static io.ballerina.lib.aws.sns.observability.SnsObservabilityConstants.NONE;

/**
 * Unit tests of the Amazon SNS observability logic that the Ballerina tests cannot reach.
 */
public class SnsObservabilityTest {

    private static final String TOPIC_ARN = "arn:aws:sns:us-east-1:123456789012:orders";
    private static final String FIFO_TOPIC_ARN = "arn:aws:sns:us-east-1:123456789012:orders.fifo";

    @Test
    public void testTopicArn() {
        SnsDestination destination = SnsDestination.ofArn(TOPIC_ARN);
        Assert.assertEquals(destination.template(), "orders");
        Assert.assertEquals(destination.kind(), "topic");
        Assert.assertEquals(destination.name(), TOPIC_ARN);
        Assert.assertEquals(SnsDestination.ofArn(FIFO_TOPIC_ARN).template(), "orders.fifo");
    }

    @Test
    public void testSubscriptionArnTemplatesItsTopic() {
        String arn = TOPIC_ARN + ":6b0e71bd-7e97-4d97-80ce-4a0994e55286";
        SnsDestination destination = SnsDestination.ofArn(arn);
        Assert.assertEquals(destination.template(), "orders");
        Assert.assertEquals(destination.kind(), "topic");
        Assert.assertEquals(destination.name(), arn);
    }

    @Test
    public void testApplicationAndEndpointArns() {
        String application = "arn:aws:sns:us-east-1:123456789012:app/GCM/MyApplication";
        SnsDestination applicationDestination = SnsDestination.ofArn(application);
        Assert.assertEquals(applicationDestination.template(), "app/GCM/MyApplication");
        Assert.assertEquals(applicationDestination.kind(), "application");

        // Every endpoint of one application is one series: the endpoint id stays on the span
        String endpoint = "arn:aws:sns:us-east-1:123456789012:endpoint/GCM/MyApplication/"
                + "12345678-90ab-cdef-1234-567890abcdef";
        SnsDestination endpointDestination = SnsDestination.ofArn(endpoint);
        Assert.assertEquals(endpointDestination.template(), "endpoint/GCM/MyApplication");
        Assert.assertEquals(endpointDestination.kind(), "endpoint");
        Assert.assertEquals(endpointDestination.name(), endpoint);
        Assert.assertEquals(SnsDestination.ofArn("arn:aws:sns:us-east-1:1:endpoint/GCM").template(), "endpoint/GCM");
    }

    @Test
    public void testInvalidArnsHaveNoDestination() {
        Assert.assertEquals(SnsDestination.ofArn(null), SnsDestination.NO_DESTINATION);
        Assert.assertEquals(SnsDestination.ofArn("orders"), SnsDestination.NO_DESTINATION);
        Assert.assertEquals(SnsDestination.ofArn("arn:aws:sns:us-east-1"), SnsDestination.NO_DESTINATION);
        Assert.assertEquals(SnsDestination.ofArn("arn:aws:sns:us-east-1:123456789012:"),
                SnsDestination.NO_DESTINATION);
        Assert.assertEquals(SnsDestination.ofArn("arn:aws:sns:us-east-1:123456789012::x"),
                SnsDestination.NO_DESTINATION);
    }

    @Test
    public void testPhoneNumberNeverReachesATag() {
        SnsDestination destination = SnsDestination.ofTarget("PhoneNumber", "+94123456789");
        Assert.assertEquals(destination.template(), "phone_number");
        Assert.assertEquals(destination.kind(), "phone_number");
        Assert.assertNull(destination.name());
        Assert.assertFalse(SnsTracingUtil.standardSpanTags(new SnsEventObserver(true, null), destination)
                .containsKey(SnsObservabilityConstants.TAG_DESTINATION_NAME));
        Assert.assertEquals(SnsDestination.of(Map.of("Action", "OptInPhoneNumber", "phoneNumber", "+94123456789")),
                SnsDestination.PHONE_NUMBER);
    }

    @Test
    public void testPublishTargets() {
        Assert.assertEquals(SnsDestination.ofTarget("TopicArn", TOPIC_ARN).template(), "orders");
        Assert.assertEquals(SnsDestination.ofTarget("TargetArn",
                "arn:aws:sns:us-east-1:1:endpoint/APNS/App/abc").template(), "endpoint/APNS/App");
        Assert.assertEquals(SnsDestination.ofTarget("TopicArn", ""), SnsDestination.NO_DESTINATION);
        Assert.assertEquals(SnsDestination.ofTarget("TopicArn", null), SnsDestination.NO_DESTINATION);
    }

    @Test
    public void testDestinationOfRequestParameters() {
        Assert.assertEquals(SnsDestination.of(null), SnsDestination.NO_DESTINATION);
        Assert.assertEquals(SnsDestination.of(Map.of()), SnsDestination.NO_DESTINATION);
        Assert.assertEquals(SnsDestination.of(Map.of("Action", "ListTopics")), SnsDestination.NO_DESTINATION);
        Assert.assertEquals(SnsDestination.of(Map.of("Action", "GetTopicAttributes", "TopicArn", TOPIC_ARN))
                .template(), "orders");
        Assert.assertEquals(SnsDestination.of(Map.of("Action", "Unsubscribe", "SubscriptionArn",
                TOPIC_ARN + ":abc")).template(), "orders");
        Assert.assertEquals(SnsDestination.of(Map.of("Action", "TagResource", "ResourceArn", TOPIC_ARN))
                .template(), "orders");
        Assert.assertEquals(SnsDestination.of(Map.of("Action", "CreateTopic", "Name", "orders")),
                new SnsDestination("orders", "topic", null));
        // A name only names a topic when a topic is being created
        Assert.assertEquals(SnsDestination.of(Map.of("Action", "CreatePlatformApplication", "Name", "app")),
                SnsDestination.NO_DESTINATION);
        Assert.assertEquals(SnsDestination.of(Map.of("Action", "CreateTopic", "Name", "")),
                SnsDestination.NO_DESTINATION);
        // An empty ARN does not hide the next parameter
        Map<String, String> parameters = new HashMap<>();
        parameters.put("TopicArn", "");
        parameters.put("PhoneNumber", "+94123456789");
        Assert.assertEquals(SnsDestination.of(parameters), SnsDestination.PHONE_NUMBER);
    }

    @Test
    public void testParseEndpoint() {
        assertEndpoint("https://sns.us-east-1.amazonaws.com", "sns.us-east-1.amazonaws.com", "443");
        assertEndpoint("http://localhost:4566", "localhost", "4566");
        assertEndpoint("http://LocalStack", "localstack", "80");
        assertEndpoint("https://sns.eu-west-1.amazonaws.com:8443/path?x=1", "sns.eu-west-1.amazonaws.com", "8443");
        assertEndpoint("sns.us-east-1.amazonaws.com", "sns.us-east-1.amazonaws.com", "443");
        assertEndpoint("http://[::1]:4566/", "::1", "4566");
        assertEndpoint("https://[2001:db8::1]", "2001:db8::1", "443");
        assertEndpoint("http://localhost:", "localhost", "80");
        // User information never reaches a tag
        assertEndpoint("https://user:secret@sns.us-east-1.amazonaws.com", "sns.us-east-1.amazonaws.com", "443");
        assertEndpoint(null, NONE, NONE);
        assertEndpoint("  ", NONE, NONE);
        assertEndpoint("https:///path", NONE, NONE);
    }

    private static void assertEndpoint(String url, String host, String port) {
        String[] server = SnsEventObserver.parseEndpoint(url);
        Assert.assertEquals(server[0], host, url);
        Assert.assertEquals(server[1], port, url);
    }

    @Test
    public void testLinkState() {
        SnsEventObserver observer = new SnsEventObserver(true, "https://sns.us-east-1.amazonaws.com");
        Assert.assertEquals(observer.getLinkState(), SnsEventObserver.LinkState.NEW);
        observer.linkState(false);
        Assert.assertEquals(observer.getLinkState(), SnsEventObserver.LinkState.DOWN);
        observer.linkState(true);
        Assert.assertEquals(observer.getLinkState(), SnsEventObserver.LinkState.UP);
        observer.linkState(true);
        Assert.assertEquals(observer.getLinkState(), SnsEventObserver.LinkState.UP);
        observer.linkState(false);
        Assert.assertEquals(observer.getLinkState(), SnsEventObserver.LinkState.DOWN);
        observer.linkState(true);
        observer.closed();
        Assert.assertEquals(observer.getLinkState(), SnsEventObserver.LinkState.CLOSED);
        // A call after close() does not bring the link back, and a second close() changes nothing
        observer.linkState(true);
        observer.closed();
        Assert.assertEquals(observer.getLinkState(), SnsEventObserver.LinkState.CLOSED);
    }

    @Test
    public void testDisabledObserverRecordsNothing() {
        SnsEventObserver observer = SnsEventObserver.of(null);
        Assert.assertFalse(observer.isEnabled());
        Assert.assertEquals(observer.getServerAddress(), NONE);
        observer.linkState(true);
        observer.published(SnsDestination.ofArn(TOPIC_ARN), 1, 1, 10);
        observer.closed();
        Assert.assertEquals(observer.getLinkState(), SnsEventObserver.LinkState.NEW);
    }

    @Test
    public void testPublishedWithMetricsOffDoesNotThrow() {
        SnsEventObserver observer = new SnsEventObserver(true, "https://sns.us-east-1.amazonaws.com");
        observer.published(SnsDestination.ofArn(TOPIC_ARN), 3, 2, 30);
        observer.published(SnsDestination.NO_DESTINATION, 0, 0, 0);
    }

    @Test
    public void testTagRuntimeContext() {
        ObserverContext context = new ObserverContext();
        SnsEventObserver.tagRuntimeContext(context, SnsDestination.ofArn(TOPIC_ARN));
        Map<String, String> tags = tagsOf(context);
        Assert.assertEquals(tags.get("module"), "aws.sns");
        Assert.assertEquals(tags.get("protocol"), "http");
        Assert.assertEquals(tags.get("type"), "client");
        Assert.assertEquals(tags.get("destination.template"), "orders");
        Assert.assertEquals(tags.get("host"), SnsMetricsUtil.getInstanceUrl());
        // Nothing to tag, and no context is created
        SnsEventObserver.tagRuntimeContext(null, SnsDestination.NO_DESTINATION);
        Assert.assertNull(SnsEventObserver.tagRuntimeCall(null, SnsDestination.NO_DESTINATION));
    }

    @Test
    public void testEventObserverContextTags() {
        Map<String, String> identity = tagsOf(new SnsEventObserverContext(null, null));
        Assert.assertEquals(identity, Map.of("module", "aws.sns", "protocol", "http", "type", "client",
                "server.address", NONE, "server.port", NONE));
        Map<String, String> withDestination = tagsOf(new SnsEventObserverContext("sns.us-east-1.amazonaws.com",
                "443", SnsDestination.PHONE_NUMBER));
        Assert.assertEquals(withDestination.get("destination.template"), "phone_number");
        Assert.assertEquals(withDestination.get("destination.kind"), "phone_number");
        Assert.assertEquals(withDestination.get("server.address"), "sns.us-east-1.amazonaws.com");
    }

    @Test
    public void testStandardSpanTags() {
        SnsEventObserver observer = new SnsEventObserver(true, "http://localhost:4566");
        Map<String, String> tags = SnsTracingUtil.standardSpanTags(observer, SnsDestination.ofArn(TOPIC_ARN));
        Assert.assertEquals(tags, Map.of("server.address", "localhost", "server.port", "4566",
                "destination.kind", "topic", "destination.name", TOPIC_ARN));
    }

    @Test
    public void testUntracedCallHasNoTraceContext() {
        Assert.assertTrue(SnsTracingUtil.traceContext(null).isEmpty());
        Assert.assertTrue(SnsTracingUtil.traceContext(new ObserverContext()).isEmpty());
        SnsTracingUtil.traceCall(null, new SnsEventObserver(true, null), SnsDestination.NO_DESTINATION);
        SnsTracingUtil.tracePublish(null, Map.of("event.id", "1"));
        Assert.assertEquals(SnsObservability.traceContext(null).size(), 0);
    }

    @Test
    public void testTraceContextOfHeaders() {
        String traceparent = "00-0af7651916cd43dd8448eb211c80319c-b7ad6b7169203331-01";
        Map<String, String> headers = new HashMap<>();
        headers.put("traceparent", traceparent);
        headers.put("tracestate", "vendor=value");
        headers.put("baggage", "");
        headers.put("x-other", "ignored");
        Map<String, String> traceContext = SnsTracingUtil.traceContextOf(headers);
        Assert.assertEquals(traceContext, Map.of("traceparent", traceparent, "tracestate", "vendor=value"));
        // traceparent is the first key, so it is the first one added to a message
        Assert.assertEquals(traceContext.keySet().iterator().next(), "traceparent");

        // Without a traceparent the others name no span
        Assert.assertTrue(SnsTracingUtil.traceContextOf(Map.of("tracestate", "vendor=value")).isEmpty());
        Map<String, String> emptyTraceparent = new HashMap<>(headers);
        emptyTraceparent.put("traceparent", "");
        Assert.assertTrue(SnsTracingUtil.traceContextOf(emptyTraceparent).isEmpty());
        Assert.assertTrue(SnsTracingUtil.traceContextOf(null).isEmpty());
    }

    @Test
    public void testEntryPointsNeverThrow() {
        Assert.assertFalse(SnsObservability.isObservabilityEnabled());
        // A missing client gets the disabled observer, and a failing attach is swallowed
        SnsObservability.attach(null, StringUtils.fromString("https://sns.us-east-1.amazonaws.com"));
        SnsObservability.observeCall(null, null, null);
        SnsObservability.published(null, null, StringUtils.fromString("TopicArn"),
                StringUtils.fromString(TOPIC_ARN), 1, 0, 10, null);
        SnsObservability.published(null, null, null, null, 0, 1, 0, null);
        SnsObservability.observeLink(null, true);
        SnsObservability.observeClosed(null);
    }

    @Test
    public void testToStringMap() {
        BMap<BString, Object> map = ValueCreator.createMapValue(
                TypeCreator.createMapType(PredefinedTypes.TYPE_STRING));
        map.put(StringUtils.fromString("TopicArn"), StringUtils.fromString(TOPIC_ARN));
        map.put(StringUtils.fromString("Action"), StringUtils.fromString("Publish"));
        Assert.assertEquals(SnsObservability.toStringMap(map), Map.of("TopicArn", TOPIC_ARN, "Action", "Publish"));
        Assert.assertTrue(SnsObservability.toStringMap(null).isEmpty());
    }

    @Test
    public void testInstanceUrlIsResolvedOnce() {
        Assert.assertEquals(SnsMetricsUtil.getInstanceUrl(), SnsMetricsUtil.getInstanceUrl());
    }

    private static Map<String, String> tagsOf(ObserverContext context) {
        Map<String, String> tags = new HashMap<>();
        for (Tag tag : context.getAllTags()) {
            tags.put(tag.getKey(), tag.getValue());
        }
        return tags;
    }
}
