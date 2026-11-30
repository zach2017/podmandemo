package com.example.hallpass.web;

import com.example.hallpass.keycloak.KeycloakException;
import com.example.hallpass.pass.UnknownCardException;

import org.springframework.http.HttpStatus;
import org.springframework.http.ProblemDetail;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;

/**
 * Turns errors into small, tidy JSON answers the page can show.
 *
 * <p>The answer follows a standard shape called "problem details" (RFC 9457):
 * {@code {"title": "...", "status": 502, "detail": "..."}}.
 */
@RestControllerAdvice
class ApiExceptionHandler {

    /** 502 "Bad Gateway" = "I am fine, but the server I depend on is not." */
    @ExceptionHandler(KeycloakException.class)
    ProblemDetail keycloakProblem(KeycloakException ex) {
        ProblemDetail problem = ProblemDetail.forStatusAndDetail(HttpStatus.BAD_GATEWAY, ex.getMessage());
        problem.setTitle("No hall pass");
        return problem;
    }

    /** 404 "Not Found" = "there is no such thing here." */
    @ExceptionHandler(UnknownCardException.class)
    ProblemDetail unknownCard(UnknownCardException ex) {
        ProblemDetail problem = ProblemDetail.forStatusAndDetail(HttpStatus.NOT_FOUND, ex.getMessage());
        problem.setTitle("No such ID card");
        return problem;
    }
}
