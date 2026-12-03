package com.uiptv.ui.util;

import com.uiptv.model.ThemeAccent;
import org.junit.jupiter.api.Test;

import java.nio.charset.StandardCharsets;
import java.util.Base64;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

class ThemeStylesheetResolverTest {

    @Test
    void getDefaultResourcePath_resolvesCorrectPaths() {
        assertEquals("/application.css", ThemeStylesheetResolver.getDefaultResourcePath(false));
        assertEquals("/dark-application.css", ThemeStylesheetResolver.getDefaultResourcePath(true));
    }

    @Test
    void readDefaultStylesheetContent_loadsCssFromResources() throws Exception {
        String lightContent = ThemeStylesheetResolver.readDefaultStylesheetContent(getClass(), false);
        assertTrue(lightContent.contains(".root"));
        assertTrue(lightContent.contains("-fx-font-size"));

        String darkContent = ThemeStylesheetResolver.readDefaultStylesheetContent(getClass(), true);
        assertTrue(darkContent.contains(".root"));
        assertTrue(darkContent.contains("-fx-base"));
    }

    @Test
    void profileJsonTextAreaOverridesFocusedAccentOutline() throws Exception {
        String lightContent = ThemeStylesheetResolver.readDefaultStylesheetContent(getClass(), false);
        String darkContent = ThemeStylesheetResolver.readDefaultStylesheetContent(getClass(), true);

        assertProfileJsonTextAreaFocusOverride(lightContent);
        assertProfileJsonTextAreaFocusOverride(darkContent);
    }

    @Test
    void buildSceneRootStyle_appliesFontScaling() {
        assertTrue(ThemeStylesheetResolver.buildSceneRootStyle(100).contains("13.000"));
        assertTrue(ThemeStylesheetResolver.buildSceneRootStyle(125).contains("16.250"));
        assertTrue(ThemeStylesheetResolver.buildSceneRootStyle(150).contains("19.500"));
    }

    @Test
    void resolveStylesheetUrl_withZoom_includesFontOverride() {
        String url = ThemeStylesheetResolver.resolveStylesheetUrl(getClass(), false, 110);
        String css = decodeCss(url);
        assertTrue(css.contains(".root"));
        assertTrue(css.contains("-fx-font-size: 14.300"));
    }

    @Test
    void resolveStylesheetUrl_returnsBuiltInResourceUrl() {
        String lightUrl = ThemeStylesheetResolver.resolveStylesheetUrl(getClass(), false);
        String darkUrl = ThemeStylesheetResolver.resolveStylesheetUrl(getClass(), true);
        assertTrue(lightUrl.contains("application.css"));
        assertTrue(darkUrl.contains("dark-application.css"));
    }

    @Test
    void blueAccentLeavesTheBuiltInPaletteUntouched() throws Exception {
        String css = ".root { -uiptv-accent: #0d6efd; } .item { -fx-text-fill: #0b57d0; }";

        assertEquals(css, ThemeStylesheetResolver.applyAccentHue(css, ThemeAccent.BLUE));
    }

    @Test
    void selectedAccentRecoloursBlueShadesAndPreservesSemanticRed() {
        String css = ".root { -uiptv-accent: #0d6efd; } .selected { -fx-background-color: #dbeafe; }"
                + " .error { -fx-text-fill: #dc2626; }";

        String recoloured = ThemeStylesheetResolver.applyAccentHue(css, ThemeAccent.GREEN);

        assertTrue(recoloured.contains(ThemeAccent.GREEN.colorHex()));
        assertTrue(recoloured.contains("#dc2626"));
        assertFalse(recoloured.contains("#dbeafe"));
    }

    @Test
    void graphiteRemovesTheBlueTintFromTheAccentPalette() {
        String recoloured = ThemeStylesheetResolver.applyAccentHue(
                ".root { -uiptv-accent: #0d6efd; }", ThemeAccent.GRAPHITE);

        assertTrue(recoloured.contains(ThemeAccent.GRAPHITE.colorHex()));
    }

    @Test
    void pinkAccentIsClearlyDistinctFromRed() {
        String recoloured = ThemeStylesheetResolver.applyAccentHue(
                ".root { -uiptv-accent: #0d6efd; }", ThemeAccent.PINK);

        assertEquals("#ec4899", ThemeAccent.PINK.colorHex());
        assertTrue(recoloured.contains("-uiptv-accent: #ec4899"));
        assertNotEquals(ThemeAccent.RED.colorHex(), ThemeAccent.PINK.colorHex());
    }

    @Test
    void accentWashUsesTheSelectedHueInBothThemesAtLowOpacity() throws Exception {
        String light = ThemeStylesheetResolver.readDefaultStylesheetContent(getClass(), false);
        String dark = ThemeStylesheetResolver.readDefaultStylesheetContent(getClass(), true);

        String pinkLight = ThemeStylesheetResolver.applyAccentHue(light, ThemeAccent.PINK);
        String pinkDark = ThemeStylesheetResolver.applyAccentHue(dark, ThemeAccent.PINK);

        assertTrue(pinkLight.contains("-uiptv-accent-wash: rgba(236, 72, 153, 0.01)"));
        assertTrue(pinkDark.contains("-uiptv-accent-wash: rgba(236, 72, 153, 0.01375)"));
        assertTrue(pinkLight.contains(".uiptv-page-header {\n    -fx-spacing: 5;"));
        assertFalse(pinkLight.contains(".uiptv-page-header {\n    -fx-background-color: -uiptv-glass-surface, -uiptv-accent-wash;"));
        assertFalse(pinkDark.contains(".uiptv-page-header {\n    -fx-background-color: -uiptv-glass-surface, -uiptv-accent-wash;"));
        assertTrue(pinkDark.contains(".uiptv-pill-bar {\n    -fx-background-color: -uiptv-glass-surface, -uiptv-accent-wash;"));
        assertTrue(pinkLight.contains(".uiptv-app-tabs {\n    -fx-background-color: -uiptv-app-bg;"));
        assertTrue(pinkDark.contains(".watching-now-page {\n    -fx-background-color: -uiptv-app-bg;"));
        assertFalse(pinkLight.contains("-uiptv-app-bg, -uiptv-accent-wash"));
        assertFalse(pinkDark.contains("-uiptv-app-bg, -uiptv-accent-wash"));
    }

    @Test
    void selectedRadioIndicatorUsesTheStrongSwitchAccentInBothThemes() throws Exception {
        String light = ThemeStylesheetResolver.readDefaultStylesheetContent(getClass(), false);
        String dark = ThemeStylesheetResolver.readDefaultStylesheetContent(getClass(), true);

        assertTrue(light.contains(".radio-button:selected > .radio {\n    -fx-border-color: -uiptv-switch-on;"));
        assertTrue(light.contains(".radio-button:selected > .radio > .dot {\n    -fx-background-color: -uiptv-switch-on;"));
        assertTrue(dark.contains(".radio-button:selected > .radio {\n    -fx-border-color: -uiptv-switch-on;"));
        assertTrue(dark.contains(".radio-button:selected > .radio > .dot {\n    -fx-background-color: -uiptv-switch-on;"));
    }

    @Test
    void accentHueKeepsPaleSelectionShadesPale() {
        String recoloured = ThemeStylesheetResolver.applyAccentHue(
                ".selected { -fx-background-color: #dbeafe; }", ThemeAccent.PURPLE);

        assertFalse(recoloured.contains("#dbeafe"));
        assertFalse(recoloured.contains("#ffffff"));
    }

    private static String decodeCss(String dataUrl) {
        String prefix = "data:text/css;base64,";
        String payload = dataUrl.substring(prefix.length());
        return new String(Base64.getDecoder().decode(payload), StandardCharsets.UTF_8);
    }

    private static void assertProfileJsonTextAreaFocusOverride(String css) {
        // Normalize platform line endings so tests pass on Windows (CRLF) and Unix (LF)
        String normalized = css.replace("\r\n", "\n");
        assertTrue(normalized.contains(".account-info-profile-text-area:focused"));
        assertTrue(normalized.contains("-fx-focus-color: transparent"));
        assertTrue(normalized.contains("-fx-faint-focus-color: transparent"));
        assertTrue(normalized.contains("-fx-background-radius: 0"));
        assertTrue(normalized.contains("-fx-border-radius: 0"));
        assertTrue(normalized.contains(".account-info-profile-text-area > .scroll-pane,\n.account-info-profile-text-area > .scroll-pane > .viewport"));
        assertTrue(normalized.contains(".account-info-profile-text-area:focused {\n    -fx-background-color: -uiptv-surface;\n    -fx-background-insets: 0;\n    -fx-border-color: -uiptv-border-subtle;\n    -fx-effect: none;"));
    }
}
