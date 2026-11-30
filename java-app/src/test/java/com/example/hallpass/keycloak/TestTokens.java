package com.example.hallpass.keycloak;

import java.nio.charset.StandardCharsets;
import java.util.Base64;

/** Builds pretend tokens for tests. */
public final class TestTokens {

    private TestTokens() {
    }

    /**
     * Wraps some JSON so it looks like a JWT: {@code header.payload.signature}.
     * The signature is nonsense on purpose. The app must not depend on it.
     */
    public static String jwt(String payloadJson) {
        return encode("{\"alg\":\"RS256\",\"typ\":\"JWT\"}") + "." + encode(payloadJson) + "." + encode("not-a-real-signature");
    }

    public static String encode(String text) {
        return Base64.getUrlEncoder().withoutPadding().encodeToString(text.getBytes(StandardCharsets.UTF_8));
    }
}
