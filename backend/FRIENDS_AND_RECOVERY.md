# Connections and account recovery

## Friends

Deploy the mobile build and API together. The friend endpoints require bearer authentication and the existing migration 0007 for practice sessions and member locks. The same private Supabase Storage bucket as Learn holds a separate contacts.json file per member. No additional SQL migration is needed. Keep this bucket private and restrict object access to the API.

- POST /api/v1/friends accepts a sessionId from the call summary or Progress history. The API resolves the other participant.
- GET /api/v1/friends returns contacts grouped by state (received, sent, friends). The response includes a real name and photo only for accepted friends. Call history retains nicknames.
- PUT /api/v1/friends/:id accepts an action of accept, reject, cancel or remove. Only the recipient can accept or reject. Either friend can remove the relationship.
- A friend whose account was deleted or suspended is left out of the list.
- Blocking hides the relationship and clears it. The server serializes decisions on the canonical contact record. A secondary index only locates the record and cannot authorize a disclosure.

## Android password recovery

Add `lingualink://auth/reset` to Authentication → URL Configuration → Redirect URLs in the Supabase project used by the app. Keep the recovery email template’s default ConfirmationURL link. For a numeric recovery code the email template can also display `{{ .Token }}`. Never log codes or recovery URLs.

From Log in → Forgot password?, request the email and open it on the same Android device. If the redirect isn't configured, copy the original email link into the verification field **before** opening it, or use the code if present. An already consumed or expired link requires a new email; the app says so when one is opened. Only the newest email works, and Gmail may fold its link away under ••• when it groups the emails. If the app closes on the Reset password page, it opens there again until the password is saved or the member logs out. Choose a new password and verify login. For a signed-in change go to Profile → Account settings → Change password and confirm the current password.
