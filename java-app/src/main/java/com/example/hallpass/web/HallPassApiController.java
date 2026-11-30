package com.example.hallpass.web;

import com.example.hallpass.pass.HallPass;
import com.example.hallpass.pass.HallPassService;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpSession;

import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * The address the button calls.
 *
 * <p>It is a POST, not a GET, because pressing the button <em>does</em> something
 * (it logs in to Keycloak). Spring Security checks the CSRF token on every POST,
 * so only our own page can press this button.
 */
@RestController
@RequestMapping("/api/hall-pass")
class HallPassApiController {

    private final HallPassService hallPassService;

    HallPassApiController(HallPassService hallPassService) {
        this.hallPassService = hallPassService;
    }

    /**
     * Gets a pass and remembers it for this visitor.
     *
     * @return 204 "No Content" when it worked. The browser then opens /pass.
     */
    @PostMapping
    ResponseEntity<Void> create(HttpServletRequest request) {
        HallPass pass = hallPassService.requestPass();

        HttpSession session = request.getSession(true);
        // Fresh session id now that the session holds something worth protecting.
        request.changeSessionId();
        session.setAttribute(PageController.PASS_SESSION_KEY, pass);

        return ResponseEntity.noContent().build();
    }
}
