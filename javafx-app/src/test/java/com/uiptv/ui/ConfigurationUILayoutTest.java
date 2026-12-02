package com.uiptv.ui;

import com.uiptv.testsupport.DbBackedUiTest;
import com.uiptv.testsupport.FxTestSupport;
import com.uiptv.util.I18n;
import javafx.scene.Node;
import javafx.scene.Parent;
import javafx.scene.Scene;
import javafx.scene.control.Hyperlink;
import javafx.scene.control.Labeled;
import javafx.scene.control.ScrollPane;
import javafx.scene.control.ToggleButton;
import javafx.scene.layout.Pane;
import javafx.scene.layout.Region;
import javafx.scene.paint.Color;
import javafx.scene.paint.Paint;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

import java.lang.reflect.Field;
import java.util.ArrayList;
import java.util.List;
import java.util.Objects;

import static com.uiptv.testsupport.FxTestSupport.runOnFxThread;
import static com.uiptv.testsupport.FxTestSupport.waitForFxEvents;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

class ConfigurationUILayoutTest extends DbBackedUiTest {
    @Test
    void tmdbLinksUseAccentInDarkTheme() throws Exception {
        List<Paint> linkColors = runOnFxThread(() -> {
            ConfigurationUI ui = new ConfigurationUI(null, null);
            ui.setStyle("-uiptv-accent: #34c759;");
            Scene scene = new Scene(ui, 900, 720);
            scene.getStylesheets().add(Objects.requireNonNull(
                    ConfigurationUILayoutTest.class.getResource("/dark-application.css")
            ).toExternalForm());
            ui.applyCss();
            ui.layout();

            List<Paint> colors = List.of(
                    tmdbLink(ui, "tmdbApiGuideLink").getTextFill(),
                    tmdbLink(ui, "tmdbApiKeyPageLink").getTextFill()
            );
            scene.setRoot(new Pane());
            return colors;
        });
        waitForFxEvents();

        assertEquals(List.of(Color.web("#34c759"), Color.web("#34c759")), linkColors);
    }

    @Test
    void webServerLinksAreNotUnderlinedAndHelpLinkUsesAccentInDarkTheme() throws Exception {
        record Snapshot(boolean httpUnderlined, boolean httpsUnderlined, Paint helpColor) {}
        Snapshot snapshot = runOnFxThread(() -> {
            ConfigurationUI ui = new ConfigurationUI(null, null);
            ui.setStyle("-uiptv-accent: #34c759;");
            Scene scene = new Scene(ui, 900, 720);
            scene.getStylesheets().add(Objects.requireNonNull(
                    ConfigurationUILayoutTest.class.getResource("/dark-application.css")
            ).toExternalForm());
            ui.applyCss();
            ui.layout();

            Snapshot result = new Snapshot(
                    settingsLink(ui, "openServerLink").isUnderline(),
                    settingsLink(ui, "openSecureServerLink").isUnderline(),
                    settingsLink(ui, "webServerHelpLink").getTextFill()
            );
            scene.setRoot(new Pane());
            return result;
        });
        waitForFxEvents();

        assertFalse(snapshot.httpUnderlined());
        assertFalse(snapshot.httpsUnderlined());
        assertEquals(Color.web("#34c759"), snapshot.helpColor());
    }

    @Test
    void openingSettingsAndSavingAnotherPreferencePreservesSystemTheme() throws Exception {
        var service = com.uiptv.service.ConfigurationService.getInstance();
        var configuration = service.read();
        configuration.applyThemeMode(com.uiptv.model.ThemeMode.SYSTEM);
        service.save(configuration);

        runOnFxThread(() -> {
            var ui = new ConfigurationUI(null);
            var build = ConfigurationUI.class.getDeclaredMethod(
                    "buildConfigurationToSave", com.uiptv.model.Configuration.class);
            build.setAccessible(true);
            var saved = (com.uiptv.model.Configuration) build.invoke(ui, configuration);
            assertEquals(com.uiptv.model.ThemeMode.SYSTEM, saved.resolveThemeMode());
            return null;
        });
    }

    @BeforeAll
    static void setUpJavaFx() throws Exception {
        FxTestSupport.initJavaFx();
    }

    @Test
    void settingsSidebarSitsBesideTheScrollableSettings() throws Exception {
        runOnFxThread(() -> {
            ConfigurationUI ui = new ConfigurationUI(null, null);
            Scene scene = new Scene(ui, 960, 760);
            ui.applyCss();
            ui.layout();

            Node sidebar = findByStyle(ui, "settings-popup-sidebar");
            Node content = findByStyle(ui, "settings-popup-content");
            assertTrue(sidebar.localToScene(sidebar.getBoundsInLocal()).getMaxX()
                    <= content.localToScene(content.getBoundsInLocal()).getMinX());
            List<Node> navigation = new ArrayList<>();
            collectByStyle(sidebar, "settings-popup-nav-item", navigation);
            assertEquals(6, navigation.stream().filter(node -> node.getId() != null && node.getId().startsWith("settings-nav-")).count());
            assertTrue(navigation.stream().anyMatch(node -> "settings-nav-server".equals(node.getId())));
            List<Node> shortcutGroups = new ArrayList<>();
            collectByStyle(sidebar, "settings-popup-nav-shortcuts", shortcutGroups);
            assertEquals(shortcutGroups.size(), shortcutGroups.stream().filter(Node::isVisible).count());
            var search = (javafx.scene.control.TextField) sidebar.lookup(".text-field");
            search.setText(I18n.tr("configWebServer"));
            List<Node> visibleCards = new ArrayList<>();
            collectByStyle(content, "settings-section-card", visibleCards);
            assertEquals(1, visibleCards.size());
            scene.setRoot(new Pane());
            return null;
        });
        waitForFxEvents();
    }

    @Test
    void scrollingSelectsTheSectionAndSubsectionInBothDirections() throws Exception {
        runOnFxThread(() -> {
            ConfigurationUI ui = new ConfigurationUI(null, null);
            Scene scene = new Scene(ui, 960, 480);
            ui.applyCss();
            ui.layout();

            var scroll = (ScrollPane) ui.lookup("#settings-content-scroll");
            var players = (ToggleButton) ui.lookup("#settings-nav-players");
            var appearance = (ToggleButton) ui.lookup("#settings-nav-appearance");
            var tmdb = (ToggleButton) ui.lookup("#settings-nav-tmdb");
            var pane = (Region) scroll.getContent();
            var sections = new ArrayList<Node>();
            collectByStyle(pane, "settings-section-card", sections);
            double scrollableHeight = pane.getHeight() - scroll.getViewportBounds().getHeight();

            double appearancePosition = sections.get(2).getLayoutY() / scrollableHeight;
            assertTrue(appearancePosition > 0 && appearancePosition < 1);
            scroll.setVvalue(appearancePosition);
            assertTrue(appearance.isSelected());
            scroll.setVvalue(1);
            assertTrue(tmdb.isSelected());
            var shortcuts = new ArrayList<Node>();
            collectByStyle(ui, "settings-popup-nav-shortcut", shortcuts);
            assertEquals(List.of(I18n.tr("configTmdbApiGuideLink")), shortcuts.stream()
                    .map(ToggleButton.class::cast)
                    .filter(ToggleButton::isSelected)
                    .map(ToggleButton::getText)
                    .toList());

            scroll.setVvalue(0);
            assertTrue(players.isSelected());
            assertFalse(tmdb.isSelected());
            assertTrue(shortcuts.stream().map(ToggleButton.class::cast).noneMatch(ToggleButton::isSelected));
            scene.setRoot(new Pane());
            return null;
        });
        waitForFxEvents();
    }

    @Test
    void parentalLockAccessIsOnlyRestrictionSwitchInSettingsForm() throws Exception {
        List<Boolean> labelPresence = runOnFxThread(() -> {
            ConfigurationUI ui = new ConfigurationUI(null, null);
            Scene scene = new Scene(ui, 900, 720);
            scene.getStylesheets().add(Objects.requireNonNull(
                    ConfigurationUILayoutTest.class.getResource("/application.css")
            ).toExternalForm());
            ui.applyCss();
            ui.layout();

            boolean hasParentalLockAccess = containsLabeledText(ui, I18n.tr("filterLockStateToggleLabel"));
            boolean hasPauseRestrictions = containsLabeledText(ui, "Pause parental lock restrictions");

            scene.setRoot(new Pane());
            return List.of(hasParentalLockAccess, hasPauseRestrictions);
        });
        waitForFxEvents();

        assertTrue(labelPresence.get(0));
        assertFalse(labelPresence.get(1));
    }

    @Test
    void themePillBarKeepsTheLabelOnTheLeftAndTheOptionsOnOneRow() throws Exception {
        List<double[]> metrics = runOnFxThread(() -> {
            ConfigurationUI ui = new ConfigurationUI(null, null);
            Scene scene = new Scene(ui, 520, 720);
            scene.getStylesheets().add(Objects.requireNonNull(
                    ConfigurationUILayoutTest.class.getResource("/application.css")
            ).toExternalForm());
            ui.applyCss();
            ui.resize(900, 900);
            ui.layout();
            ui.layout();

            // The theme row is the one whose direct children are a label and a pill bar.
            Node row = null;
            Node label = null;
            Node pill = null;
            List<Node> rows = new ArrayList<>();
            collectRowsWithLabelAndPill(ui, rows);
            for (Node candidate : rows) {
                for (Node child : ((Parent) candidate).getChildrenUnmodifiable()) {
                    if (child instanceof Labeled) {
                        label = child;
                    } else if (child.getStyleClass().contains("uiptv-pill-bar")) {
                        pill = child;
                    }
                }
                if (label != null && pill != null) {
                    row = candidate;
                    break;
                }
            }

            // Measured from a pill so the height assertion is independent of the applied font size.
            double baseFontSize = 13;
            double rowWidth = row == null ? 0 : row.getLayoutBounds().getWidth();
            double labelWidth = label == null ? 0 : label.getLayoutBounds().getWidth();
            double pillHeight = pill instanceof Region r2 ? r2.getHeight() : 0;
            double pillWidth = pill == null ? 0 : pill.getLayoutBounds().getWidth();

            scene.setRoot(new Pane());
            return List.of(new double[]{rowWidth, labelWidth, pillHeight, pillWidth, baseFontSize});
        });
        waitForFxEvents();

        double[] m = metrics.get(0);
        double rowWidth = m[0];
        double labelWidth = m[1];
        double pillHeight = m[2];
        double pillWidth = m[3];
        double scale = m[4] / 13.0;

        // Row and children must be visible with real widths: the earlier percentage-column layout collapsed
        // the label to 1px and the pill bar to 3px, rendering a tall narrow strip instead of the options.
        assertTrue(rowWidth > 300, "Theme row should span the settings card, was " + rowWidth);
        assertTrue(labelWidth > 80, "Theme label should keep a readable width, was " + labelWidth);
        assertTrue(pillWidth > 200, "Theme pill bar should take the remaining width, was " + pillWidth);

        // 35% of the usable width (row width minus the 12px gap), allowing for rounding.
        double usable = rowWidth - 12;
        assertEquals(usable * 0.35, labelWidth, 1.0);

        // One row of options, not a wrapped multi-row block.
        assertEquals(40 * scale, pillHeight, 0.01);
    }

    @Test
    void settingsCardsStackVerticallyWithActionsAtTheBottom() throws Exception {
        List<double[]> cards = runOnFxThread(() -> {
            ConfigurationUI ui = new ConfigurationUI(null, null);
            Scene scene = new Scene(ui, 1800, 1600);
            scene.getStylesheets().add(Objects.requireNonNull(
                    ConfigurationUILayoutTest.class.getResource("/application.css")
            ).toExternalForm());
            ui.applyCss();
            ui.resize(1800, 1600);
            ui.layout();
            ui.layout();

            List<Node> cardNodes = new ArrayList<>();
            collectByStyle(ui, "settings-section-card", cardNodes);
            List<double[]> measurements = new ArrayList<>();
            for (Node cardNode : cardNodes) {
                if (!(cardNode instanceof Parent card)) {
                    continue;
                }
                List<Node> children = card.getChildrenUnmodifiable();
                if (children.isEmpty() || !(children.getLast() instanceof Region actions)) {
                    continue;
                }
                measurements.add(new double[]{
                        cardNode.getLayoutY(),
                        cardNode.getLayoutBounds().getHeight(),
                        actions.getLayoutY() + actions.getLayoutBounds().getHeight(),
                        cardNode.getLayoutBounds().getHeight() - ((Region) cardNode).getInsets().getBottom()
                });
            }
            scene.setRoot(new Pane());
            return measurements;
        });
        waitForFxEvents();

        assertEquals(6, cards.size());
        for (double[] card : cards) {
            assertEquals(card[3], card[2], 1.0, "Save/Restore actions should stay at the card bottom");
        }
        for (int index = 1; index < cards.size(); index++) {
            double[] previous = cards.get(index - 1);
            assertTrue(cards.get(index)[0] >= previous[0] + previous[1],
                    "Settings sections should stack in a single column");
        }
    }

    private static void collectRowsWithLabelAndPill(Node node, List<Node> found) {
        if (node instanceof Parent parent) {
            boolean hasLabel = parent.getChildrenUnmodifiable().stream().anyMatch(Labeled.class::isInstance);
            boolean hasPill = parent.getChildrenUnmodifiable().stream()
                    .anyMatch(c -> c.getStyleClass().contains("uiptv-pill-bar"));
            if (hasLabel && hasPill) {
                found.add(node);
            }
            for (Node child : parent.getChildrenUnmodifiable()) {
                collectRowsWithLabelAndPill(child, found);
            }
        }
    }

    private static Node findByStyle(Node node, String styleClass) {
        if (node.getStyleClass().contains(styleClass)) {
            return node;
        }
        if (node instanceof Parent parent) {
            for (Node child : parent.getChildrenUnmodifiable()) {
                Node match = findByStyle(child, styleClass);
                if (match != null) {
                    return match;
                }
            }
        }
        return null;
    }

    private static void collectByStyle(Node node, String styleClass, List<Node> found) {
        if (node.getStyleClass().contains(styleClass)) {
            found.add(node);
        }
        if (node instanceof Parent parent) {
            for (Node child : parent.getChildrenUnmodifiable()) {
                collectByStyle(child, styleClass, found);
            }
        }
    }

    private static boolean containsLabeledText(Node node, String text) {
        if (node instanceof Labeled labeled && text.equals(labeled.getText())) {
            return true;
        }
        if (node instanceof Parent parent) {
            for (Node child : parent.getChildrenUnmodifiable()) {
                if (containsLabeledText(child, text)) {
                    return true;
                }
            }
        }
        return false;
    }

    private static Hyperlink tmdbLink(ConfigurationUI ui, String fieldName) {
        return settingsLink(ui, fieldName);
    }

    private static Hyperlink settingsLink(ConfigurationUI ui, String fieldName) {
        try {
            Field field = ConfigurationUI.class.getDeclaredField(fieldName);
            field.setAccessible(true);
            return (Hyperlink) field.get(ui);
        } catch (ReflectiveOperationException e) {
            throw new IllegalStateException(e);
        }
    }
}
