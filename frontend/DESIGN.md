# Zenify web music design

Use [music-design.css](src/app/music-design.css) for shared values and [home-layout.css](src/app/home-layout.css) for scrolling shelves. New imports both through the global stylesheet and page import. Search uses the same scale in discover/search.css. Older /discover links redirect to /search. Keep the sidebar, player and lyrics on their own layout rules.

## Reference measurements

The supplied desktop capture is 1920 × 919 device pixels. At 125% display scaling the browser is about 1536 × 735 CSS pixels. The table gives design targets measured from the screenshots. Font metrics, weights, colors and radii are visual estimates implemented as the following values. Multiply reference lengths by var(--music-unit) in calc(). Never apply a second CSS zoom.

| Role | Reference px | CSS px at 125% | Weight |
| --- | --- | --- | --- |
| Page heading | 42 / 50 | 33.6 / 40 | 700 |
| Shelf heading | 22 / 27 | 17.6 / 21.6 | 700 |
| Feature title and artist | 22 / 27 | 17.6 / 21.6 | 500 |
| Uppercase label | 14 / 18 | 11.2 / 14.4 | 700 |
| Card name, artist, feature caption | 15 / 19 | 12 / 15.2 | 500 |
| Song name | 16 / 21 | 12.8 / 16.8 | 500 |
| Gutter, column gap | 50, 25 | 40, 20 | |
| New banner, corner radius | 735 × 421, 12 | 588 × 336.8, 9.6 | |
| Banner caption inset, inset cover, radius | 20, 75, 5 | 16, 60, 4 | |
| Home Top Picks, radius | 355 × 473, 12 | 284 × 378.4, 9.6 | |
| Square artwork, radius | 279 × 279, 8 | 223.2 × 223.2, 6.4 | |
| Song column, row height | 481.67, 69 | 385.33, 55.2 | |
| Song thumbnail, radius, gap | 50, 6, 20 | 40, 4.8, 16 | |
| Search recent result, thumbnail | 350 × 88, 53 | 280 × 70.4, 42.4 | |
| Search top result, thumbnail | 475 × 148, 113 | 380 × 118.4, 90.4 | |

Use SF Pro through --font-display for headings and --font-ui for copy. Keep language fallbacks in typography.css. Use #202020 for the music canvas, #ededed for headings, #dedede for names, #a7a7a7 for secondary text. Use 1 CSS px inset white at 12% on artwork and 10% for row separators.

## Building a page

- Use music-page-title and music-section-title for new headings. Use music-card-copy for titles and music-card-meta for credits. Existing standard routed headings and desktop media cards inherit these roles. Keep specialized type for artwork, dialogs and controls.
- Wrap shelves in zen-home and zen-home-shelves. Use zen-home-shelf, zen-home-section-heading, zen-home-shelf-wrap, zen-home-scroll and zen-home-cell as in [New](src/app/new/page.tsx). Keep each flex cell shrink-proof. Derive widths from the content container so side panels can resize it.
- At full width allow 1520 reference pixels for cards plus gaps. Divide by the visible column count and subtract 25. Use two banners, four Top Picks, five covers or three song columns. Leave the next item partially visible. Song columns contain four tracks on New and three on Search.
- New starts at x375, y40. Follow the 50px title line with 34px whitespace, an 18px label, 3px gap, two 27px lines and 20px before the image at y219. Leave 56px between shelves and 16px after each 27px heading. First square row starts at y739. Leave 5px before copy. Clamp names to two lines and credits to one.
- Below 768 CSS px, Home and New use a 20px gutter, 14px gap, 34px page title and 21px headings. Keep native horizontal scroll and keyboard access. Check at 390px and 1536px with a 260px desktop sidebar.

## New page data

New uses the website endpoint search/web/new with Home language preferences. The server sorts dated JioSaavn releases newest first and filters out future releases. Active pages check every 15 minutes and refresh stale data on focus. A cached feed can be served for up to 24 hours during upstream failures.

Featured singles and song rows start a Zenify queue. Charts and playlists open a Zenify track list with Play all. Albums open the existing Zenify album route. Use provider IDs for all actions and keep remote artwork URLs separate from navigation.

## Desktop sidebar

Use components/sidebar.css for navigation. At 125% scaling the 260 CSS px sidebar measures 325 device pixels. Each row is 36 CSS px high with a 4px gap, 8px radius and 20px left inset. Use 20px icons in #50caff with a 6px label gap. SF Text labels are 14.4px regular, selected labels and account names are semibold, and group headings are 12px semibold. Only the navigation list scrolls. The desktop account menu opens upward from the fixed footer. Keep Get App in the header and search input on /search.

## Mini-player and action menus

Desktop player at 125% scaling measures 835 x 70 device pixels (668 x 56 CSS px). Use 32px control cells, 12px column gaps, 34px cover art and an 8px text gap. The 362px progress rail shares its horizontal edges with artwork and the menu button. Hovering or dragging blurs the metadata and menu together by 5px. Below 520px of available player width, keep shuffle and repeat in More.

Use TrackActionsDropdown for all media actions and AnimatedDropdown for custom menus. Use context row for individual songs even within artist or playlist pages. Use album, playlist or artist only for whole collections. Desktop uses a 184px glass panel with 6px radius, 32px rows, 13px labels, 16px symbols on the right and inset hairlines. Mobile keeps 44px rows in its bottom sheet.

## Library layouts

Use CollectionGrid for Recently Added, Recently Played, Albums and All Playlists. At 1920 x 919 with 125% scaling the first column starts at x375. Recently Added starts at y40. The titled grids start at y60. Five 275px square covers use 25px gaps and 8px corners. Keep up to two title lines and one muted credit line. Playlist cards link to /playlist/:id.

Artists uses a 300px list with 67.5px rows and 45px circular portraits beside the selected artist's releases. Songs uses 55px striped rows and 45px artwork. Favourite Songs uses a 338px square hero, 45px controls, 67.5px divided rows and 50px artwork. On phones, use two cover columns, a horizontal artist selector and stacked song credits.

## Release and playlist detail
Use ReleaseDetail for albums and singles. Measurements use --music-unit at the 1920 reference width.
Start artwork 55 units down, 338 square with a 12 radius. Leave 42 units to the title.
Title and artist are 32/38 at weights 700 and 400. Metadata uses 15, notes 16/22.
Controls are 45 high, Play is 163 wide, gap 15. Leave 51 before the first 57.5 track row.
Playlists use LibrarySongs on #202020 with 67.5 rows and 50 square thumbnails.
Artist banners move 55% of the scroll distance during exit. Reduced motion uses normal scrolling.
