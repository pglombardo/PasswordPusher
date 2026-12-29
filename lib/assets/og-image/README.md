# Open Graph share image

Source for the default `og:image` / `twitter:image` served as
`app/assets/images/og-image.png` (1200×630, opaque, ~1.91:1).

The HTML template composites the stock shield (`logo-transparent-sm-bare.png`)
onto the default theme background (`--bs-gray-100`) with the Roboto faces the
app already ships, the wordmark **Password Pusher**, and a short tagline. Keep
the important content inside the centered 1000×500 safe area so square crops
(X, Slack, iMessage) still show the shield and name.

Regenerate after editing `template.html`:

```bash
# Pillow is required to flatten and optimize the PNG.
pip3 install pillow
./lib/assets/og-image/render.sh
```

Commit the updated `app/assets/images/og-image.png` with the template.
