import SwiftUI

/// The page, with the bar floating over its bottom edge, or the field in the
/// bar's place.
struct BrowserView: View {
    let browser: Browser
    @Environment(\.colorScheme) private var colorScheme

    /// Over a page, the page's; over Field's own screens, the app's, but
    /// Private's are always dark, from the frame the slide starts.
    private var statusTone: ColorScheme? {
        let own = browser.fieldOpen || browser.tabs.gridShown || browser.tab.failure != nil || browser.tab.url == nil
        if browser.privately { return own ? .dark : browser.tab.tone ?? .dark }
        return own ? nil : browser.tab.tone
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            StageView(browser: browser, openSaved: {
                SavedSheets.showList(browser.saved) { url in
                    // Opened in the tab on screen, whose card grows into the page.
                    browser.go(to: url)
                    browser.hideTabs()
                }
            }) {
                // Straight from the tap, not from inside SwiftUI's next update.
                browser.settingsShown = true
                SettingsSheet.present(browser.history, open: { url in
                    // As from Saved: in the tab on screen, whose card grows into the page.
                    browser.go(to: url)
                    browser.hideTabs()
                }, cleared: {
                    browser.everyday.forgetClosed()
                    // The page each PDF was left on is history too.
                    PDFPlaceStore.shared.forget()
                }) { browser.settingsShown = false }
            }
                // Edge to edge, under the status bar too, as in Safari: the
                // page is one surface from top to bottom.
                .ignoresSafeArea(.container)
                .ignoresSafeArea(.keyboard)

            // Always there, so the message has a parent to fade out of when
            // the page that replaced it paints (Tab.recover).
            ZStack {
                if let failure = browser.tab.failure, !browser.tabs.gridShown {
                    Trouble(message: failure, action: browser.tab.blocked == nil ? "Try again" : "Load anyway", retry: browser.tab.retry)
                        .transition(.opacity)
                }
            }
            // Private is always dark, but only what belongs to it.
            .environment(\.colorScheme, browser.privately ? .dark : colorScheme)

            // An off-topic page, asked whether it can wait.
            FocusPrompt(browser: browser)

            // Over the grid too, where Tidy's and the stale tabs' Undo are.
            Toast(toaster: browser.toaster)
                .padding(.bottom, Bar.height + 14 + (browser.tabs.gridShown ? browser.tabs.overRow : 0))
                .environment(\.colorScheme, browser.privately ? .dark : colorScheme)

            // The bar, which is also the field: one surface on the keyboard.
            // It lays itself out against the window and the keyboard.
            FieldSurfaceHost(browser: browser)
                .ignoresSafeArea()
                // The grid has its own row along the bottom; the Stage fades
                // the bar in its place, on the grid's own timeline.
                .allowsHitTesting(!browser.tabs.gridShown)
        }
        .background(Palette.ground)
        .background { if TouchMarks.isOn { TouchMarksInstaller() } }
        .modifier(StatusTone(tone: statusTone))
        // Settings is made ahead of the tap (SettingsSheet), but never
        // between keystrokes or under a coasting page.
        .onAppear {
            SettingsSheet.prepareSoon(browser.history) {
                let scroll = browser.tab.web?.scrollView
                return browser.fieldOpen || scroll?.isTracking == true || scroll?.isDecelerating == true
            }
            SavedSheets.prepareSoon(browser.saved) {
                let scroll = browser.tab.web?.scrollView
                return browser.fieldOpen || scroll?.isTracking == true || scroll?.isDecelerating == true
            }
            Capture.prepareSoon {
                let scroll = browser.tab.web?.scrollView
                return browser.fieldOpen || scroll?.isTracking == true || scroll?.isDecelerating == true
            }
            TidySheets.prepareSoon {
                let scroll = browser.tab.web?.scrollView
                return browser.fieldOpen || scroll?.isTracking == true || scroll?.isDecelerating == true
            }
        }
    }
}

/// The status bar over the page takes the page's tone, since the page runs
/// under it: dark text over a white page even in a dark app. Over anything
/// Field draws itself (the field, an error) it's the app's own.
private struct StatusTone: ViewModifier {
    let tone: ColorScheme?

    func body(content: Content) -> some View {
        if #available(iOS 27, *) {
            content.toolbarColorScheme(tone, for: .statusBar)
        } else {
            content
        }
    }
}
