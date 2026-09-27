# Scheduled Block and Timeline Position Design

## Scope

Update the normal Day and Week timeline views only.

## Scheduled blocks

- Remove the visible `Scheduled` status label from timed blocks.
- Show location instead when it exists and the block has enough height.
- Keep time higher priority than location.
- Allow the title to use one, two, or three lines as block height permits.
- Use the child category color for the block background and scheduled dashed border.
- Increase scheduled background opacity and use a thicker dashed border.
- Add an approximately 5-point leading rail using the parent category color. When no parent exists, use the category's own color so content alignment remains stable.

## Timeline navigation

- Day-to-day navigation preserves the visible timeline minute and its viewport position.
- Week-to-week navigation preserves the visible timeline minute and its viewport position.
- Day and Week retain independent positions.
- Date/week changes must not animate vertically or reset to the default position.
- Initial appearance still uses the existing default position; `Now` still scrolls to the current time.
- Date/week changes may use a subtle horizontal transition, but the time grid must not visibly jump vertically.

## Verification

- Build macOS and iOS Simulator targets.
- Manually verify short, medium, and tall scheduled blocks, categories with and without a parent, and repeated Day/Week navigation around a non-default time.
