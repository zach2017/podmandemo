package com.example.hallpass;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.boot.context.properties.ConfigurationPropertiesScan;
import org.springframework.boot.security.autoconfigure.UserDetailsServiceAutoConfiguration;

/**
 * Starts the app.
 *
 * <p>This app has no user accounts of its own, so we switch off the part of
 * Spring Security that would invent a default user and password.
 */
@SpringBootApplication(exclude = UserDetailsServiceAutoConfiguration.class)
@ConfigurationPropertiesScan
public class HallPassApplication {

    public static void main(String[] args) {
        SpringApplication.run(HallPassApplication.class, args);
    }
}
