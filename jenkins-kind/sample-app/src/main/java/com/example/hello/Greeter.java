package com.example.hello;

import java.util.List;
import java.util.stream.Gatherers;

/** Builds the greeting lines printed by {@link Main}. */
public final class Greeter {

    private Greeter() {
    }

    /**
     * Greets the given names, two per line.
     *
     * <p>The pairing uses a stream gatherer ({@link Gatherers#windowFixed(int)}). Gatherers became a
     * permanent part of the JDK in Java 24 (JEP 485), so this class does not compile on anything older.
     *
     * @param greeting the word(s) to open every line with, for example {@code "Hello"}
     * @param names    who to greet; blank entries are ignored
     * @return one line per pair of names
     */
    public static List<String> greet(String greeting, List<String> names) {
        return names.stream()
                .map(String::strip)
                .filter(name -> !name.isEmpty())
                .gather(Gatherers.windowFixed(2))
                .map(pair -> greeting + ", " + String.join(" & ", pair) + "!")
                .toList();
    }
}
