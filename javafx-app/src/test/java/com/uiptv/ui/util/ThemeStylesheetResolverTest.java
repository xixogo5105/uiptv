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
    void standardBlueAndGreenBasesAreUsedAcrossBothThemes() throws Exception {
        assertEquals("#0088ff", ThemeAccent.BLUE.colorHex());
        assertEquals("#34c759", ThemeAccent.GREEN.colorHex());
        String[] accentShadeTokens = {
                "-uiptv-action-hover-bg",
                "-uiptv-action-pressed-bg",
                "-uiptv-header-action-hover-bg",
                "-uiptv-selected-card-bg",
                "-uiptv-selected-card-border",
                "-uiptv-selected-card-fg",
                "-uiptv-selected-card-muted-fg"
        };

        for (boolean darkTheme : new boolean[]{false, true}) {
            String css = ThemeStylesheetResolver.readDefaultStylesheetContent(getClass(), darkTheme);
            for (ThemeAccent accent : ThemeAccent.values()) {
                String recoloured = ThemeStylesheetResolver.applyAccentHue(css, accent, darkTheme);
                assertEquals(expectedAccent(accent, darkTheme), rootVariableValue(recoloured, "-uiptv-badge-blue"));
                assertFalse(recoloured.contains("#dbeafe"));
                for (String token : accentShadeTokens) {
                    assertNotEquals(rootVariableValue(css, token), rootVariableValue(recoloured, token),
                            token + " should follow " + accent);
                }
                if (!darkTheme) {
                    assertTrue(contrastAgainstWhite(expectedAccent(accent, false)) >= 4.5,
                            accent + " light-theme accent must meet WCAG AA for normal text");
                }
            }
        }
    }

    private static String expectedAccent(ThemeAccent accent, boolean darkTheme) {
        if (darkTheme) return accent.colorHex();
        return switch (accent) {
            case BLUE -> "#0066cc";
            case GREEN -> "#14803c";
            case PURPLE -> "#8e35b5";
            case PINK -> "#c2185b";
            case RED -> "#c62828";
            case ORANGE -> "#b45309";
            case YELLOW -> "#8a6500";
            case GRAPHITE -> "#59595e";
        };
    }

    private static double contrastAgainstWhite(String hex) {
        int red = Integer.parseInt(hex.substring(1, 3), 16);
        int green = Integer.parseInt(hex.substring(3, 5), 16);
        int blue = Integer.parseInt(hex.substring(5, 7), 16);
        double luminance = 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue);
        return 1.05 / (luminance + 0.05);
    }

    private static double linear(int channel) {
        double value = channel / 255.0;
        return value <= 0.04045 ? value / 12.92 : Math.pow((value + 0.055) / 1.055, 2.4);
    }

    @Test
    void dialogSvgGlyphsUseTheSelectedAccentInBothThemes() throws Exception {
        for (boolean darkTheme : new boolean[]{false, true}) {
            String css = ThemeStylesheetResolver.readDefaultStylesheetContent(getClass(), darkTheme);
            assertTrue(css.contains(".uiptv-dialog-glyph-background {\n    -fx-fill: -uiptv-accent;"));
            assertTrue(css.contains(".uiptv-dialog-glyph-mark {\n    -fx-fill: ladder(-uiptv-accent, #ffffff 49%, #111318 50%);"));
        }
    }

    @Test
    void selectedAccentRecoloursBlueShadesAndPreservesSemanticRed() {
        String css = ".root { -uiptv-accent: #0088ff; } .selected { -fx-background-color: #dbeafe; }"
                + " .error { -fx-text-fill: #dc2626; }";

        String recoloured = ThemeStylesheetResolver.applyAccentHue(css, ThemeAccent.GREEN);

        assertTrue(recoloured.contains(ThemeAccent.GREEN.colorHex()));
        assertTrue(recoloured.contains("#dc2626"));
        assertFalse(recoloured.contains("#dbeafe"));
    }

    @Test
    void graphiteRemovesTheBlueTintFromTheAccentPalette() {
        String recoloured = ThemeStylesheetResolver.applyAccentHue(
                ".root { -uiptv-accent: #0088ff; }", ThemeAccent.GRAPHITE);

        assertTrue(recoloured.contains(ThemeAccent.GRAPHITE.colorHex()));
    }

    @Test
    void pinkAccentIsClearlyDistinctFromRed() {
        String recoloured = ThemeStylesheetResolver.applyAccentHue(
                ".root { -uiptv-accent: #0088ff; }", ThemeAccent.PINK);

        assertEquals("#ec4899", ThemeAccent.PINK.colorHex());
        assertTrue(recoloured.contains("-uiptv-accent: #ec4899"));
        assertNotEquals(ThemeAccent.RED.colorHex(), ThemeAccent.PINK.colorHex());
    }

    @Test
    void accentWashIsAbsentFromDesktopThemeSurfaces() throws Exception {
        String light = ThemeStylesheetResolver.readDefaultStylesheetContent(getClass(), false);
        String dark = ThemeStylesheetResolver.readDefaultStylesheetContent(getClass(), true);

        assertFalse(light.contains("-uiptv-accent-wash"));
        assertFalse(dark.contains("-uiptv-accent-wash"));
        assertTrue(light.contains(".uiptv-page-header {\n    -fx-spacing: 5;"));
        assertTrue(dark.contains(".uiptv-page-header {\n    -fx-spacing: 5;"));
        assertTrue(light.contains(".uiptv-pill-bar {\n    -fx-background-color: -uiptv-glass-surface;"));
        assertTrue(dark.contains(".uiptv-pill-bar {\n    -fx-background-color: -uiptv-glass-surface;"));
        assertTrue(light.contains(".uiptv-app-tabs {\n    -fx-background-color: -uiptv-app-bg;"));
        assertTrue(dark.contains(".watching-now-page {\n    -fx-background-color: -uiptv-app-bg;"));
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
    void settingsSaveFeedbackUsesAccentVariantsInsteadOfFixedGreen() throws Exception {
        String light = ThemeStylesheetResolver.applyAccentHue(
                ThemeStylesheetResolver.readDefaultStylesheetContent(getClass(), false), ThemeAccent.PINK);
        String dark = ThemeStylesheetResolver.applyAccentHue(
                ThemeStylesheetResolver.readDefaultStylesheetContent(getClass(), true), ThemeAccent.PINK);
        String successButtonRule = ".settings-footer-button-success,\n.settings-footer-button-success:hover,\n"
                + ".settings-footer-button-success:focused {\n"
                + "    -fx-background-color: -uiptv-selected-card-bg;\n    -fx-border-color: -uiptv-accent;";
        String successIconRule = ".settings-footer-success-icon {\n    -fx-text-fill: -uiptv-accent;";

        assertTrue(light.contains(successButtonRule));
        assertTrue(dark.contains(successButtonRule));
        assertTrue(light.contains(successIconRule));
        assertTrue(dark.contains(successIconRule));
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

    private static String rootVariableValue(String css, String variable) {
        String declaration = variable + ": ";
        int start = css.indexOf(declaration);
        assertTrue(start >= 0, "Missing root variable " + variable);
        int valueStart = start + declaration.length();
        int end = css.indexOf(';', valueStart);
        assertTrue(end >= 0, "Missing value terminator for " + variable);
        return css.substring(valueStart, end).trim();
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
