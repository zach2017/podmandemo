package com.example.samldemo;

import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;

import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.Authentication;
import org.springframework.security.saml2.provider.service.authentication.Saml2AuthenticatedPrincipal;
import org.springframework.security.web.csrf.CsrfToken;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.util.HtmlUtils;

@RestController
public class HomeController {

    @GetMapping(value = "/public", produces = MediaType.TEXT_HTML_VALUE)
    public String publicPage() {
        return page("Public page", "<p>No login needed here. <a href=\"/\">Go to the protected page</a>.</p>");
    }

    @GetMapping(value = "/", produces = MediaType.TEXT_HTML_VALUE)
    public String home(Authentication authentication, CsrfToken csrf) {
        Map<String, List<Object>> attributes = attributes(authentication);

        String rows = attributes.entrySet().stream()
                .map(e -> "<tr><td>%s</td><td>%s</td></tr>".formatted(
                        esc(e.getKey()), esc(String.valueOf(e.getValue()))))
                .collect(Collectors.joining("\n"));

        String body = """
                <p>Signed in via SAML as <strong>%s</strong> (Java %s).</p>
                <h2>SAML attributes</h2>
                <table>%s</table>
                <p><a href="/admin">Admin page</a> (needs the <code>app-admin</code> role)</p>
                <form method="post" action="/logout">
                  <input type="hidden" name="%s" value="%s">
                  <button type="submit">Log out</button>
                </form>
                """.formatted(esc(authentication.getName()), Runtime.version().feature(),
                rows, csrf.getParameterName(), csrf.getToken());
        return page("Welcome", body);
    }

    @GetMapping(value = "/admin", produces = MediaType.TEXT_HTML_VALUE)
    public ResponseEntity<String> admin(Authentication authentication) {
        boolean isAdmin = attributes(authentication)
                .getOrDefault("Role", List.of())
                .contains("app-admin");
        if (!isAdmin) {
            return ResponseEntity.status(403)
                    .body(page("Forbidden", "<p>You need the <code>app-admin</code> role. <a href=\"/\">Back</a></p>"));
        }
        return ResponseEntity.ok(page("Admin", "<p>Hello admin " + esc(authentication.getName())
                + ". <a href=\"/\">Back</a></p>"));
    }

    @SuppressWarnings("deprecation") // simplest accessor for SAML attributes; still supported
    private static Map<String, List<Object>> attributes(Authentication authentication) {
        if (authentication.getPrincipal() instanceof Saml2AuthenticatedPrincipal principal) {
            return principal.getAttributes();
        }
        return Map.of();
    }

    private static String esc(String s) {
        return HtmlUtils.htmlEscape(s);
    }

    private static String page(String title, String body) {
        return """
                <!doctype html>
                <html><head><meta charset="utf-8"><title>%s</title>
                <style>
                  body{font-family:system-ui,sans-serif;max-width:46rem;margin:3rem auto;padding:0 1rem}
                  table{border-collapse:collapse}td{border:1px solid #ccc;padding:.3rem .6rem}
                </style></head>
                <body><h1>%s</h1>%s</body></html>
                """.formatted(esc(title), esc(title), body);
    }
}
