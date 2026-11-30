package com.example.hallpass.web;

import com.example.hallpass.pass.HallPass;

import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.SessionAttribute;

/**
 * Serves the two HTML pages.
 */
@Controller
class PageController {

    /** Name under which the pass is kept in the visitor's session. */
    static final String PASS_SESSION_KEY = "hallPass";

    /** The start page with the button. */
    @GetMapping("/")
    String home() {
        return "index";
    }

    /**
     * The hall pass page. It only shows up after the button worked.
     * No pass in the session yet? Back to the start page.
     */
    @GetMapping("/pass")
    String pass(@SessionAttribute(name = PASS_SESSION_KEY, required = false) HallPass pass, Model model) {
        if (pass == null) {
            return "redirect:/";
        }
        model.addAttribute("pass", pass);
        return "pass";
    }
}
