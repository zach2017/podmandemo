package com.example.samldemo;

import static org.springframework.security.config.Customizer.withDefaults;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.web.SecurityFilterChain;

/**
 * SAML 2.0 login against Keycloak.
 * The relying-party registration itself (entity ID, keys, IdP metadata URL)
 * comes from application.yml, which Ansible renders into /opt/app/config.
 */
@Configuration
public class SecurityConfig {

    @Bean
    SecurityFilterChain securityFilterChain(HttpSecurity http) throws Exception {
        http
            .authorizeHttpRequests(auth -> auth
                .requestMatchers("/public", "/actuator/health", "/actuator/health/**", "/error").permitAll()
                .anyRequest().authenticated())
            .saml2Login(withDefaults())     // /saml2/authenticate/..., /login/saml2/sso/...
            .saml2Logout(withDefaults())    // POST /logout -> SAML single logout
            .saml2Metadata(withDefaults()); // /saml2/service-provider-metadata/{registrationId}
        return http.build();
    }
}
