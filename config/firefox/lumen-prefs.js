// ---- Lumen Firefox settings, macOS port (appended after textfox's user.js) ----
// The start page URL placeholder is filled in by install.sh.

// Option (Alt) is Lumen's window-management key: a lone Alt press must not
// pop up the menu bar.
user_pref("ui.key.menuAccessKeyFocuses", false);

// -- Less clutter --
user_pref("browser.ipProtection.enabled", false);              // built-in VPN button
user_pref("identity.fxaccounts.toolbar.enabled", false);       // account button
user_pref("browser.profiles.enabled", false);                  // Profiles menu
user_pref("browser.tabs.firefox-view", false);                 // Firefox View
user_pref("browser.ml.chat.enabled", false);                   // AI chatbot sidebar
user_pref("browser.ml.chat.shortcuts", false);
user_pref("browser.ml.linkPreview.enabled", false);            // AI link previews
user_pref("browser.tabs.groups.smart.enabled", false);         // AI tab-group names
user_pref("sidebar.revamp", true);                             // vertical tabs on the left
user_pref("sidebar.verticalTabs", true);
user_pref("sidebar.main.tools", "history,bookmarks");          // no AI chat / extra tools
user_pref("sidebar.visibility", "always-show");
user_pref("browser.toolbars.bookmarks.visibility", "never");
user_pref("extensions.pocket.enabled", false);
user_pref("browser.shell.checkDefaultBrowser", false);
user_pref("browser.aboutwelcome.enabled", false);              // no first-run welcome tour
user_pref("browser.aboutConfig.showWarning", false);
user_pref("extensions.htmlaboutaddons.recommendations.enabled", false);
user_pref("browser.newtabpage.activity-stream.asrouter.userprefs.cfr.addons", false);
user_pref("browser.newtabpage.activity-stream.asrouter.userprefs.cfr.features", false);
user_pref("browser.preferences.moreFromMozilla", false);
user_pref("browser.tabs.tabmanager.enabled", false);           // the "v" list-all-tabs button

// -- New tab: search and your own shortcuts only --
user_pref("browser.newtabpage.activity-stream.showSponsored", false);
user_pref("browser.newtabpage.activity-stream.showSponsoredTopSites", false);
user_pref("browser.newtabpage.activity-stream.feeds.section.topstories", false);
user_pref("browser.newtabpage.activity-stream.feeds.section.highlights", false);
user_pref("browser.newtabpage.activity-stream.showWeather", false);
user_pref("browser.newtabpage.activity-stream.feeds.weatherfeed", false);
user_pref("browser.newtabpage.activity-stream.feeds.topsites", true);
user_pref("browser.newtabpage.activity-stream.topSitesRows", 1);
user_pref("browser.newtabpage.activity-stream.feeds.telemetry", false);
user_pref("browser.newtabpage.activity-stream.telemetry", false);
user_pref("browser.startup.homepage", "@NEWTAB_URL@");
user_pref("browser.startup.page", 3);                          // reopen last tabs

// -- Address bar: no sponsored or "trending" suggestions --
user_pref("browser.urlbar.suggest.quicksuggest.sponsored", false);
user_pref("browser.urlbar.suggest.quicksuggest.nonsponsored", false);
user_pref("browser.urlbar.trending.featureGate", false);
user_pref("browser.urlbar.suggest.topsites", false);

// -- Speed and smoothness (macOS: WebRender and VideoToolbox hardware video
// decoding are already on by default; the Fedora NVIDIA/VAAPI prefs are gone) --
user_pref("general.smoothScroll", true);
user_pref("general.smoothScroll.msdPhysics.enabled", true);    // macOS-like glide
user_pref("browser.sessionstore.interval", 60000);             // fewer disk writes

// -- Look --
user_pref("layout.css.prefers-color-scheme.content-override", 0); // websites in dark mode

// -- Privacy: no telemetry or studies --
user_pref("datareporting.healthreport.uploadEnabled", false);
user_pref("datareporting.policy.dataSubmissionEnabled", false);
user_pref("toolkit.telemetry.enabled", false);
user_pref("toolkit.telemetry.unified", false);
user_pref("app.shield.optoutstudies.enabled", false);
user_pref("app.normandy.enabled", false);
user_pref("browser.crashReports.unsubmittedCheck.autoSubmit2", false);
