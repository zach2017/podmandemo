package com.example.hello;

import java.io.IOException;
import java.io.InputStream;
import java.io.UncheckedIOException;
import java.util.Properties;

/**
 * Reads {@code build-info.properties}, which Gradle generates at build time from the values the
 * platform provides (registry and image names from the build-config chart).
 */
final class BuildInfo {

    private static final String RESOURCE = "/build-info.properties";

    private BuildInfo() {
    }

    /** Returns the recorded build settings, or an empty set when the file is not on the classpath. */
    static Properties load() {
        Properties properties = new Properties();
        try (InputStream in = BuildInfo.class.getResourceAsStream(RESOURCE)) {
            if (in != null) {
                properties.load(in);
            }
        } catch (IOException e) {
            throw new UncheckedIOException("Cannot read " + RESOURCE, e);
        }
        return properties;
    }
}
