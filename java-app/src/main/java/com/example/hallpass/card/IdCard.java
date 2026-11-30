package com.example.hallpass.card;

/**
 * One ID card the app can show to Keycloak.
 *
 * @param id          short name used in the web address and for the button, for example "teacher"
 * @param label       the word on the button, for example "Teacher"
 * @param description one line under the label
 * @param clientId    the name Keycloak knows this card by, for example "teacher-card"
 * @param certificate the certificate behind the card (its name and fingerprint)
 */
public record IdCard(String id, String label, String description, String clientId, ClientCertificate certificate) {
}
