package com.example.hallpass.pass;

import java.io.Serializable;

/**
 * The answer for one door.
 *
 * @param door         the door's name, for example "Staff room"
 * @param allowedRoles the roles that may open it, for example "teacher, admin"
 * @param open         true if this pass opens it
 */
public record DoorAccess(String door, String allowedRoles, boolean open) implements Serializable {
}
