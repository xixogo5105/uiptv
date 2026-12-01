import 'package:desktop_flutter/backend/http_proxy_stream_server_coverage_contract.dart';
import 'package:test/test.dart';

void main() {
  const proxy = HttpProxyStreamServerCoverageContract();

  group('HttpProxyStreamServerTest', () {
    test('hlsUrisOnUnderscoreCdnHostsRemainProxied', () {
      expect(proxy.underscoreCdnHlsRewrite(), {
        "segmentUrlProxied": true
});
    });

    test('headRequestsRemainHeadUpstream', () async {
      expect(await proxy.headMethodForwarding(), {
        "responseStatus": 200,
        "upstreamMethod": "HEAD",
        "upstreamRequestCount": 1
      });
    });

    test('preservesOriginalHostWhenProviderRedirectsToNumericAddress', () async {
      expect(await proxy.redirectHostPreservation(), {
        "finalStatus": 200,
        "originalHostnameAndPortPreserved": true
      });
    });

    test('redirectDoesNotForwardCookiesToAnotherAuthority', () async {
      expect(await proxy.redirectCookieScope(), {
        "finalStatus": 200,
        "cookieForwardedToNewAuthority": false
      });
    });

    test('optionsRequestsReturnCorsContractWithoutContactingUpstream', () async {
      expect(await proxy.optionsCorsPreflight(), {
        "status": 204,
        "allowOrigin": "*",
        "allowsGet": true,
        "upstreamContacted": false
      });
    });

    test('liveProxyUsesAnUpstreamRequestThatAllowsIdleBodyPeriods', () async {
      expect(await proxy.idleBodyTimeoutPolicy(), {
        "sameUpstreamResponseReturned": true,
        "requestOptionsPresent": true,
        "responseTimeoutDisabled": true
      });
    });

    test('oversizedHlsPlaylistIsRejectedBeforeItCanConsumeUnboundedMemory', () async {
      expect(await proxy.rejectOversizedPlaylist(), {
        "status": 413
      });
    });

    test('rewritesLocalBrowserOriginAndRefererForPortalPlaybackUrls', () {
      expect(proxy.portalOriginAndRefererRewrite(), {
        "responseStatus": 200,
        "upstreamOriginUsesProviderOrigin": true,
        "upstreamRefererUsesProviderOrigin": true,
        "localOriginPortRemoved": true,
        "userAgentHasMag200": true,
        "xUserAgent": "Model: MAG250; Link: WiFi",
        "macCookieForwarded": true
});
    });

    test('rewritesHlsPlaylistUrisThroughProxy', () {
      expect(proxy.rewriteHlsUris(), {
        "status": 200,
        "cacheControl": "no-cache",
        "pragma": "no-cache",
        "childPlaylistProxied": true,
        "keyUriProxied": true,
        "segmentUriProxied": true,
        "childPlaylistOriginalUriPresent": false
});
    });

    test('privateHelpers_coverHeaderCookiesAndForwardedHeaders', () {
      expect(proxy.headerCookieAndForwardedHeaderRules(), {
        "setCookiesParsed": [
                "session=one",
                "mac=00:11"
        ],
        "cookiesClearedOnAuthorityChange": true,
        "cookiesClearedOnSchemeChange": true,
        "firstHeader": "session=one; Path=/",
        "missingHeader": "",
        "acceptForwarded": "video/*",
        "rangeForwarded": "bytes=0-10",
        "originRewritten": "http://portal.test",
        "refererRewritten": "http://portal.test/",
        "macCookieAdded": true
});
    });

    test('privateHelpers_coverOriginsQueryAndContentLength', () {
      expect(proxy.originQueryAndLengthRules(), {
        "httpOrigin": "http://example.test:8081",
        "httpsOrigin": "https://example.test",
        "invalidOrigin": "",
        "sameOriginSameAuthority": true,
        "sameOriginDifferentAuthority": false,
        "publishedHostOriginIsLocal": true,
        "localhostOriginIsLocal": true,
        "wildcardOriginIsLocal": false,
        "providerOriginIsLocal": false,
        "privateLocalProxyTargetAllowed": false,
        "underscoreCdnHost": "exa_edge_2skyd.cdn77.me",
        "carrierGradeNatBlocked": true,
        "uniqueLocalIpv6Blocked": true,
        "plusQueryDecoded": "A B",
        "missingQuery": "",
        "contentLength123": 123,
        "invalidContentLength": 0
});
    });

    test('privateHelpers_coverFallbackAndNumericPathHelpers', () {
      expect(proxy.portalFallbackAndNumericPathRules(), {
        "portalPaths": [
                true,
                true,
                true,
                false
        ],
        "fallbackWithToken": "http://host/user/pass/123.ts?token=a",
        "fallbackAlreadyTs": "http://host/user/pass/123.ts",
        "extension": "mkv",
        "missingExtension": "",
        "numericLastSegment": true,
        "nonnumericLastSegment": false,
        "asciiDigits": true,
        "mixedDigits": false
});
    });

    test('handleRejectsUnsupportedMethodsAndInvalidSources', () async {
      expect(await proxy.proxyRequestValidation(), {
        "unsupportedMethodStatus": 405,
        "allowHeader": "GET, HEAD, OPTIONS",
        "missingSourceStatus": 400,
        "rejectedTargetStatus": 400
      });
    });

    test('validationAndHlsHelpersCoverSafeAndFallbackBranches', () {
      expect(proxy.targetAndHlsSafetyRules(), {
        "emptyUrlAllowed": false,
        "ftpAllowed": false,
        "loopbackAllowed": false,
        "malformedUrlAllowed": false,
        "hostname": "example.test",
        "ipv6Host": "[2001:db8::1]",
        "malformedIpv4IsNumeric": false,
        "ipv6IsNumeric": true,
        "publicAddressBlocked": false,
        "reservedAddressBlocked": true,
        "benchmarkAddressBlocked": true,
        "plainBodyPreserved": "plain",
        "dataUriPreserved": true,
        "fileUriPreserved": true,
        "blobUriPreserved": true,
        "malformedUriPreserved": true
});
    });

    test('addressValidationCoversReservedAndMappedNetworkRanges', () {
      expect(proxy.reservedAddressRangeRules(), {
        "credentialedUrlAllowed": false,
        "portZeroAllowed": false,
        "fragmentUrlAllowed": false,
        "nullUriHost": "",
        "zeroRangeBlocked": true,
        "reserved192RangeBlocked": true,
        "documentation198RangeBlocked": true,
        "documentation203RangeBlocked": true,
        "multicastIpv4Blocked": true,
        "linkLocalIpv6Blocked": true,
        "multicastIpv6Blocked": true,
        "documentationIpv6Blocked": true,
        "emptyStringIsAsciiDigits": false,
        "emptyStringIsNumericHost": false
});
    });

    test('redirectAndFallbackHelpersValidateTargetsAndContentTypes', () {
      expect(proxy.redirectAndHlsFallbackRules(), {
        "relativeRedirectResolved": "https://provider.test/final",
        "httpsToHttpRedirectRejected": true,
        "missingLocationRejected": true,
        "numericPath406Fallback": "http://provider.test/user/pass/123.ts",
        "hlsExtensionWithoutMimeRecognized": true,
        "nonSuccessHlsRejected": true
});
    });

    test('routingAndHeaderHelpersCoverRedirectNumericAndPortalBranches', () {
      expect(proxy.redirectRoutingAndPortalHeaderRules(), {
        "redirectRetryUrl": "http://provider.test/next",
        "ordinaryRetryUrl": "",
        "validAuthority": "origin.test:8080",
        "invalidAuthority": "",
        "numericRedirectPreservesOriginalHost": "origin.test:8080",
        "missingRedirectOriginHost": "",
        "ipv4Numeric": true,
        "ipv6Numeric": true,
        "invalidIpv4Numeric": false,
        "shortIpv4LiteralValid": false,
        "oversizedIpv4OctetValid": false,
        "portalMacCookieAdded": true,
        "acceptHeader": "video/*",
        "cookieJarContainsPortalCookie": true,
        "providerOriginHeader": "http://portal.test",
        "providerRefererHeader": "http://portal.test/",
        "decodedMac": "AA:BB",
        "missingMac": ""
});
    });

    test('helperGuardsCoverMalformedHeadersOriginsAndPlaylistCandidates', () {
      expect(proxy.malformedProxyHelperGuards(), {
        "missingUriHost": "",
        "ordinaryHost": "example.test",
        "hostnameIsNumeric": false,
        "malformedIpv4Valid": false,
        "oversizedIpv4OctetValid": false,
        "invalidRedirectOriginHost": "",
        "invalidRedirectTargetHost": "",
        "emptyHeaderList": "",
        "blankHeaderValue": "",
        "nullCookieInputsHandled": true,
        "missingOriginHost": "",
        "emptyOriginSameOrigin": false,
        "malformedLocalOrigin": false,
        "malformedQuery": "",
        "defaultAccept": "*/*",
        "defaultCacheControl": "no-cache",
        "invalidUpstreamOrigin": "",
        "invalidUpstreamReferer": "",
        "nullStreamShouldRewrite": false,
        "malformedStreamShouldRewrite": false,
        "minimalPlaylistPreserved": "#EXTM3U\n",
        "malformedUriAttributePreserved": "URI=\"broken",
        "dataUriNotProxied": "data:text/plain,ok",
        "emptyUri": "",
        "negativeContentLength": 0,
        "fallbackWithoutNumericTail": "http://host/path"
});
    });

  });
}
