package com.example.hallpass.pass;

import java.io.Serial;

/**
 * Thrown when someone asks for an ID card the app does not hold.
 */
public class UnknownCardException extends RuntimeException {

    @Serial
    private static final long serialVersionUID = 1L;

    public UnknownCardException() {
        super("This app does not hold an ID card with that name.");
    }
}
