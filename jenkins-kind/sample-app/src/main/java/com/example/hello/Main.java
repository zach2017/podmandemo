package com.example.hello;

import java.util.List;
import java.util.Map;
import java.util.Properties;

/** Entry point of the hello-java24 sample. */
public final class Main {

    private Main() {
    }

    public static void main(String[] args) {
        Map<String, String> env = System.getenv();

        // Global pipeline variables: defined in ci/globals.properties and exported by the Jenkinsfile.
        String greeting = env.getOrDefault("APP_GREETING", "Hello");
        List<String> audience = List.of(env.getOrDefault("APP_AUDIENCE", "world").split(","));

        Greeter.greet(greeting, audience).forEach(System.out::println);

        // Build settings: provided by the build-config chart, baked in by Gradle.
        Properties build = BuildInfo.load();
        System.out.println();
        print("Application", build.getProperty("app.name", "hello-java24") + " " + build.getProperty("app.version", "(dev)"));
        print("Java runtime", Runtime.version() + " (feature release " + Runtime.version().feature() + ")");
        print("Runtime image", build.getProperty("image.runtime", "(not set)"));
        print("Publishes as", build.getProperty("image.reference", "(not set)"));
    }

    private static void print(String label, String value) {
        System.out.printf("%-14s %s%n", label + ":", value);
    }
}
