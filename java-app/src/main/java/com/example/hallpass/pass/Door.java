package com.example.hallpass.pass;

import java.util.Arrays;
import java.util.Collection;
import java.util.List;

/**
 * The doors in our pretend school, and which roles may open each one.
 *
 * <p>This is the reason roles exist. The app does not ask "which button was
 * pressed?". It asks "which roles did Keycloak write into the pass?" and
 * decides from that. The fancy name is role-based access control.
 */
public enum Door {

    CLASSROOM("Classroom", "student", "teacher", "admin"),
    STAFF_ROOM("Staff room", "teacher", "admin"),
    MEETING_ROOM("Parent meeting room", "parent", "teacher", "admin"),
    RECORDS_ROOM("Records room", "admin");

    private final String label;
    private final List<String> allowedRoles;

    Door(String label, String... allowedRoles) {
        this.label = label;
        this.allowedRoles = List.of(allowedRoles);
    }

    public String label() {
        return label;
    }

    public List<String> allowedRoles() {
        return allowedRoles;
    }

    /** True if at least one of the given roles may open this door. */
    public boolean opensFor(Collection<String> roles) {
        return allowedRoles.stream().anyMatch(roles::contains);
    }

    /** Tries every door with the given roles. */
    public static List<DoorAccess> check(Collection<String> roles) {
        return Arrays.stream(values())
                .map(door -> new DoorAccess(door.label(), String.join(", ", door.allowedRoles()), door.opensFor(roles)))
                .toList();
    }
}
