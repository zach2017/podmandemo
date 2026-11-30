package com.example.hallpass.web;

import com.example.hallpass.pass.HallPass;
import com.example.hallpass.pass.HallPassService;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpSession;

import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * The address the buttons call.
 *
 * <p>It is a POST, not a GET, because pressing a button <em>does</em> something
 * (it logs in to Keycloak). Spring Security checks the CSRF token on every POST,
 * so only our own page can press the buttons.
 */
@RestController
@RequestMapping("/api/hall-pass")
class HallPassApiController {

    private final HallPassService hallPassService;

    HallPassApiController(HallPassService hallPassService) {
        this.hallPassService = hallPassService;
    }

    /**
     * Shows the chosen ID card to Keycloak and remembers the pass for this visitor.
     *
     * @param cardId which card, for example "teacher". It comes from the web address:
     *               POST /api/hall-pass/teacher
     * @return 204 "No Content" when it worked. The browser then opens /pass.
     */
    @PostMapping("/{cardId}")
    ResponseEntity<Void> create(@PathVariable("cardId") String cardId, HttpServletRequest request) {
        HallPass pass = hallPassService.requestPass(cardId);

        HttpSession session = request.getSession(true);
        // Fresh session id now that the session holds something worth protecting.
        request.changeSessionId();
        session.setAttribute(PageController.PASS_SESSION_KEY, pass);

        return ResponseEntity.noContent().build();
    }
}
