# Bambuddy wiki PR (open after App Store approval)

Branch `add-layerpal` in `repos/bambuddy-wiki` adds a LayerPal card under Community Add-ons > Apps, after NozzleCast. Before opening: fork maziggy/bambuddy-wiki to pcamp96, push the branch, and switch the card link to the App Store URL if you want it there.

**Title:** Add LayerPal to Community Add-ons (Apps)

**Body:**

## Summary

Adds [LayerPal](https://github.com/pcamp96/layerpal) to the Community Add-ons page, under Apps. It's an open source (MIT) iPhone app for Bambuddy, now on the App Store. It talks to the user's own server through the public REST API and WebSocket, and needs no changes to Bambuddy.

- One Live Activity on the Lock Screen and Dynamic Island for all active prints
- Push alerts through Bambuddy's stock Webhook provider and a small open source relay ([layerpal-relay](https://github.com/pcamp96/layerpal-relay)), which people can self-host
- Printer controls, queue, cameras, inventory with QR spool assignment, maintenance and admin

## Related code PR

Not applicable, no code change in the main repo.

## Preview

Cloudflare Pages will build this PR and post a preview URL as a comment below.

## Checklist

- [ ] Preview URL renders correctly
- [x] Headings and anchors still work (check the TOC / sidebar)
- [x] Internal links still resolve
- [x] Tone and style are consistent with the rest of the wiki
