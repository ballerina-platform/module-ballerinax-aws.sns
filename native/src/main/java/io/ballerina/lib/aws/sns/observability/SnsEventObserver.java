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

import io.ballerina.runtime.api.Environment;
import io.ballerina.runtime.api.values.BObject;
import io.ballerina.runtime.observability.ObserveUtils;
import io.ballerina.runtime.observability.ObserverContext;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import java.util.Locale;

import static io.ballerina.lib.aws.sns.observability.SnsObservabilityConstants.NONE;

/**
 * The observer of one Amazon SNS client: its identity, the state of its link to the endpoint, and the entry points
 * that record what the client did. Every entry point catches what it throws, so observability never fails a call.
 */
public final class SnsEventObserver {

    private static final Logger log = LoggerFactory.getLogger(SnsEventObserver.class);

    private static final String NATIVE_DATA_KEY = "SnsEventObserver";
    private static final SnsEventObserver DISABLED = new SnsEventObserver(false, null);

    enum LinkState { NEW, UP, DOWN, CLOSED }

    private final boolean enabled;
    private final String serverAddress;
    private final String serverPort;

    private LinkState linkState = LinkState.NEW;

    SnsEventObserver(boolean enabled, String endpointUrl) {
        this.enabled = enabled;
        String[] server = parseEndpoint(endpointUrl);
        this.serverAddress = server[0];
        this.serverPort = server[1];
    }

    /**
     * Creates the observer of a client and attaches it to the Ballerina object.
     *
     * @param client      the Ballerina client
     * @param endpointUrl the URL the client sends its requests to
     */
    static void attach(BObject client, String endpointUrl) {
        SnsEventObserver observer = new SnsEventObserver(ObserveUtils.isMetricsEnabled(), endpointUrl);
        observer.registerLink();
        client.addNativeData(NATIVE_DATA_KEY, observer);
    }

    /**
     * Returns the observer attached to a Ballerina object, or one that records nothing.
     */
    static SnsEventObserver of(BObject object) {
        Object observer = object == null ? null : object.getNativeData(NATIVE_DATA_KEY);
        return observer instanceof SnsEventObserver snsEventObserver ? snsEventObserver : DISABLED;
    }

    String getServerAddress() {
        return serverAddress;
    }

    String getServerPort() {
        return serverPort;
    }

    boolean isEnabled() {
        return enabled;
    }

    synchronized LinkState getLinkState() {
        return linkState;
    }

    /**
     * Records the messages of one publish call: each one counts as published or failed on its own.
     */
    void published(SnsDestination destination, long succeeded, long failed, long bytes) {
        if (!enabled) {
            return;
        }
        try {
            SnsMetricsUtil.reportEventStage(destinationContext(destination), SnsObservabilityConstants.STAGE_PUBLISHED,
                    SnsObservabilityConstants.OUTCOME_SUCCESS, succeeded);
            SnsMetricsUtil.reportEventStage(destinationContext(destination), SnsObservabilityConstants.STAGE_PUBLISHED,
                    SnsObservabilityConstants.OUTCOME_FAILURE, failed);
            SnsMetricsUtil.reportBytesTransferred(destinationContext(destination),
                    SnsObservabilityConstants.DIRECTION_OUTBOUND, bytes);
        } catch (Throwable t) {
            log.debug("Failed to record an Amazon SNS publish", t);
        }
    }

    /**
     * Records what a call showed about the link: {@code true} when the service answered, an error answer included,
     * {@code false} when it could not be reached.
     */
    synchronized void linkState(boolean up) {
        if (!enabled || linkState == LinkState.CLOSED) {
            return;
        }
        try {
            if (up && linkState != LinkState.UP) {
                SnsMetricsUtil.reportLinksActive(context(), 1);
                linkState = LinkState.UP;
            } else if (!up && linkState == LinkState.UP) {
                SnsMetricsUtil.reportLinksActive(context(), -1);
                linkState = LinkState.DOWN;
            } else if (!up) {
                linkState = LinkState.DOWN;
            }
        } catch (Throwable t) {
            log.debug("Failed to record the link state of an Amazon SNS client", t);
        }
    }

    /**
     * Records the client being closed. A later call does not bring the link back.
     */
    synchronized void closed() {
        if (!enabled || linkState == LinkState.CLOSED) {
            return;
        }
        try {
            if (linkState == LinkState.UP) {
                SnsMetricsUtil.reportLinksActive(context(), -1);
            }
        } catch (Throwable t) {
            log.debug("Failed to record an Amazon SNS client being closed", t);
        }
        linkState = LinkState.CLOSED;
    }

    private void registerLink() {
        if (enabled) {
            SnsMetricsUtil.reportLinksActive(context(), 0);
        }
    }

    private SnsEventObserverContext context() {
        return new SnsEventObserverContext(serverAddress, serverPort);
    }

    private SnsEventObserverContext destinationContext(SnsDestination destination) {
        return new SnsEventObserverContext(serverAddress, serverPort, destination);
    }

    /**
     * Adds the standard tags to the runtime's observer context of a client call, so the runtime's own metrics can be
     * filtered like the {@code event_*} metrics.
     */
    static void tagRuntimeContext(ObserverContext context, SnsDestination destination) {
        if (context == null) {
            return;
        }
        context.addTag(SnsObservabilityConstants.TAG_MODULE, SnsObservabilityConstants.MODULE_SNS);
        context.addTag(SnsObservabilityConstants.TAG_PROTOCOL, SnsObservabilityConstants.PROTOCOL_HTTP);
        context.addTag(SnsObservabilityConstants.TAG_TYPE, SnsObservabilityConstants.TYPE_CLIENT);
        context.addTag(SnsObservabilityConstants.TAG_DESTINATION_TEMPLATE, destination.template());
        String instanceUrl = SnsMetricsUtil.getInstanceUrl();
        if (instanceUrl != null) {
            context.addTag(SnsObservabilityConstants.TAG_INSTANCE_URL, instanceUrl);
        }
    }

    /**
     * Tags the observer context of the client call running now and returns it, or {@code null} when the call is not
     * observed. A context is never created.
     */
    static ObserverContext tagRuntimeCall(Environment env, SnsDestination destination) {
        if (!ObserveUtils.isObservabilityEnabled()) {
            return null;
        }
        try {
            ObserverContext context = ObserveUtils.getObserverContextOfCurrentFrame(env);
            tagRuntimeContext(context, destination);
            return context;
        } catch (Throwable t) {
            log.debug("Failed to tag an Amazon SNS call", t);
            return null;
        }
    }

    /**
     * Returns the lower-cased host and the port of the endpoint URL: the port in the URL, or 443 for {@code https}
     * and 80 for {@code http}. User information in the URL is dropped, so it cannot reach a tag.
     */
    static String[] parseEndpoint(String endpointUrl) {
        if (endpointUrl == null || endpointUrl.isBlank()) {
            return new String[]{NONE, NONE};
        }
        String host = endpointUrl.trim();
        String port = SnsObservabilityConstants.PORT_HTTPS;
        int scheme = host.indexOf("://");
        if (scheme >= 0) {
            if ("http".equalsIgnoreCase(host.substring(0, scheme))) {
                port = SnsObservabilityConstants.PORT_HTTP;
            }
            host = host.substring(scheme + 3);
        }
        int end = indexOfAny(host, "/?#");
        if (end >= 0) {
            host = host.substring(0, end);
        }
        int userInfo = host.lastIndexOf('@');
        if (userInfo >= 0) {
            host = host.substring(userInfo + 1);
        }
        if (host.startsWith("[")) {
            int bracket = host.indexOf(']');
            if (bracket > 0) {
                String rest = host.substring(bracket + 1);
                if (rest.startsWith(":") && rest.length() > 1) {
                    port = rest.substring(1);
                }
                host = host.substring(1, bracket);
            }
        } else {
            int colon = host.lastIndexOf(':');
            if (colon > 0) {
                if (colon < host.length() - 1) {
                    port = host.substring(colon + 1);
                }
                host = host.substring(0, colon);
            }
        }
        return host.isEmpty() ? new String[]{NONE, NONE} : new String[]{host.toLowerCase(Locale.ROOT), port};
    }

    private static int indexOfAny(String value, String characters) {
        for (int i = 0; i < value.length(); i++) {
            if (characters.indexOf(value.charAt(i)) >= 0) {
                return i;
            }
        }
        return -1;
    }
}
