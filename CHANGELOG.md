# Changelog

To publish a release, add a `## x.y.z` section at the top with notes and push to main.

## 0.5.1
- The ready-made Music page style now sets the works closer together, as one continuous ruled list under each year.

## 0.5.0
- **Ask Claude.** Click **Ask Claude** in the toolbar (⌘K) or type in the box on the new Home screen, and say what you want in your own words, like "add my 2024 pieces" or "make the year headings smaller". Claude reads your pages, checks your recordings folder, prepares pieces to add, and designs how the Music page looks, checking its work with screenshots on computer and phone sizes.
- Claude can't change the live site on its own. New looks wait in a draft until you paste them into Squarespace, and you add pieces in Squarespace's editor with the app's checklist.
- Claude needs an API key from the Claude Console (platform.claude.com). Add it in **Settings › Claude**, where you can also choose the model. API use is billed by the Console, separately from a Claude subscription. The key stays in your Mac's Keychain.
- A simpler layout: a **Home** screen with the main tasks, and a sidebar with Music, Page Look, Preview, Changes and Site Settings in place of tabs.
- **Page Look** has a ready-made style for the Music page: a ruled list of works with round play buttons, in the site's own typeface. Try it with **Use the Clean List Style**; **Undo** puts back what you had.

## 0.4.0
- New **Styles** tab for the Music page. Edit CSS and see it on the live page as you type, with **Before/After** and desktop, tablet and phone widths. Nothing on the site changes until you paste the styles into Squarespace.
- **Copy for Squarespace** wraps the styles in begin and end lines, so a later version replaces them cleanly. If you already have Custom CSS, paste it in and the app merges the new styles into it.
- **Open Squarespace** shows the steps for Website › Website Tools › Custom CSS beside Squarespace's editor, and **Check If Live** confirms that exact version is on the site.

## 0.3.0
- New **Music** tab. Choose your recordings folder, and Website reads your Music page in the order visitors see it. It shows which recordings aren't on the site yet, which pieces are, and which pieces on the site have no file in the folder.
- Select pieces and click **Add to Site**. Website prepares the files (MP3 and M4A as they are, other formats converted to M4A under Squarespace's 160 MB limit), says where each one goes, and opens Squarespace's editor beside a checklist. Drag each file onto the page, save, then click **Check the Site**.
- Give any piece a second line, such as its instrumentation or a commission, to copy into its player.

## 0.2.0
- The app is now called **Website**, with a new icon.
- Updates come straight from GitHub releases. Website checks shortly after it opens and then daily, downloads new versions in the background, and installs them when you quit or click **Restart Now**. Check any time with **Website › Check for Updates…**.
- Your sites and snapshots move over from Squarespace Manager automatically.
- Install this version by hand once, because 0.1.0 can't update itself to it. You can then delete the old Squarespace Manager app.

## 0.1.0
- First build: connect a site and detect its Squarespace version and template, live preview at desktop, tablet and mobile widths, snapshots with change lists, and a plan setting.
