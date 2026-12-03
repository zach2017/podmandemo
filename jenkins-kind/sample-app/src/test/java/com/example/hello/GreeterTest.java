package com.example.hello;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.List;
import org.junit.jupiter.api.Test;

class GreeterTest {

    @Test
    void greetsNamesInPairs() {
        List<String> lines = Greeter.greet("Hello", List.of("Ada", "Linus", "Grace"));

        assertEquals(List.of("Hello, Ada & Linus!", "Hello, Grace!"), lines);
    }

    @Test
    void ignoresBlankNamesAndSurroundingSpaces() {
        List<String> lines = Greeter.greet("Hi", List.of(" Ada ", "", "  ", "Linus"));

        assertEquals(List.of("Hi, Ada & Linus!"), lines);
    }

    @Test
    void returnsNothingForAnEmptyAudience() {
        assertTrue(Greeter.greet("Hello", List.of()).isEmpty());
    }

    @Test
    void runsOnJava24OrNewer() {
        assertTrue(Runtime.version().feature() >= 24, "expected Java 24+, got " + Runtime.version());
    }
}
