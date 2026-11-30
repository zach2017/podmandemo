package com.example.hallpass.pass;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.List;

import org.junit.jupiter.api.Test;

class DoorTest {

    /** The names of the doors that open for the given roles. */
    private static List<String> openDoors(String... roles) {
        return Door.check(List.of(roles)).stream().filter(DoorAccess::open).map(DoorAccess::door).toList();
    }

    @Test
    void adminOpensEveryDoor() {
        assertThat(openDoors("admin"))
                .isEqualTo(List.of("Classroom", "Staff room", "Parent meeting room", "Records room"));
    }

    @Test
    void teacherOpensThreeDoors() {
        assertThat(openDoors("teacher")).isEqualTo(List.of("Classroom", "Staff room", "Parent meeting room"));
    }

    @Test
    void studentOpensOnlyTheClassroom() {
        assertThat(openDoors("student")).isEqualTo(List.of("Classroom"));
    }

    @Test
    void parentOpensOnlyTheMeetingRoom() {
        assertThat(openDoors("parent")).isEqualTo(List.of("Parent meeting room"));
    }

    @Test
    void noRoleOpensNothing() {
        assertThat(openDoors()).isEqualTo(List.of());
        assertThat(openDoors("janitor")).isEqualTo(List.of());
    }

    @Test
    void everyDoorIsListedEvenWhenItStaysShut() {
        assertThat(Door.check(List.of("student")).size()).isEqualTo(Door.values().length);
    }
}
