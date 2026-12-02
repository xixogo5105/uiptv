package com.uiptv.widget;

import com.uiptv.testsupport.FxTestSupport;
import com.uiptv.util.I18n;
import javafx.scene.Node;
import javafx.scene.Scene;
import javafx.scene.control.Button;
import javafx.scene.control.Label;
import javafx.scene.image.ImageView;
import javafx.scene.layout.StackPane;
import javafx.scene.paint.Color;
import javafx.scene.shape.SVGPath;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

import java.util.EnumMap;
import java.util.List;
import java.util.concurrent.atomic.AtomicReference;

import static com.uiptv.testsupport.FxTestSupport.runOnFxThread;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

class AppHeaderNavigationTest {
    @BeforeAll
    static void setUpJavaFx() throws Exception {
        FxTestSupport.initJavaFx();
    }

    @AfterEach
    void resetSharedControllers() {
        AppNavigationController.reset();
        AppHeaderNavigation.setCachedBadgeCountsForTest(-1, -1);
    }

    @Test
    void navigationButtonsFollowWebHeaderOrderAndUseController() throws Exception {
        AtomicReference<AppNavigationController.Target> selectedTarget = new AtomicReference<>();
        EnumMap<AppNavigationController.Target, Runnable> actionsMap = new EnumMap<>(AppNavigationController.Target.class);
        actionsMap.put(AppNavigationController.Target.BOOKMARKS, () -> selectedTarget.set(AppNavigationController.Target.BOOKMARKS));
        actionsMap.put(AppNavigationController.Target.ACCOUNTS, () -> selectedTarget.set(AppNavigationController.Target.ACCOUNTS));
        actionsMap.put(AppNavigationController.Target.WATCHING_NOW, () -> selectedTarget.set(AppNavigationController.Target.WATCHING_NOW));
        AppNavigationController.configure(actionsMap, AppNavigationController.Target.BOOKMARKS);

        AppHeaderNavigation navigation = runOnFxThread(() -> new AppHeaderNavigation(new Label("UIPTV")));

        assertEquals(List.of(I18n.tr("autoFavoritesTitle"), "Accounts", "Watching"), runOnFxThread(() -> navigationButtons(navigation).stream()
                .map(Button::getText)
                .toList()));
        assertEquals(I18n.tr("autoFavoritesTitle"), runOnFxThread(() -> navigationButtons(navigation).get(0).getAccessibleText()));
        assertEquals(I18n.tr("autoAccount"), runOnFxThread(() -> navigationButtons(navigation).get(1).getAccessibleText()));
        assertEquals(I18n.tr("autoWatchingNow"), runOnFxThread(() -> navigationButtons(navigation).get(2).getAccessibleText()));
        assertTrue(runOnFxThread(() -> navigationButtons(navigation).stream().allMatch(button -> button.getTooltip() == null)));
        assertTrue(runOnFxThread(() -> hasStyleClass(navigation, "app-header-brand-mark")));
        assertTrue(runOnFxThread(() -> findDescendants(navigation, ImageView.class).stream()
                .anyMatch(image -> image.getImage() != null && image.getAccessibleText().equals("UIPTV"))));
        SVGPath favoriteIcon = runOnFxThread(() -> findDescendants(
                navigationButtons(navigation).getFirst().getGraphic(), SVGPath.class).getFirst());
        assertTrue(runOnFxThread(() -> favoriteIcon.getStyleClass().contains("app-header-nav-favorite-icon")));

        runOnFxThread(() -> {
            navigationButtons(navigation).get(1).fire();
            return null;
        });

        assertEquals(AppNavigationController.Target.ACCOUNTS, selectedTarget.get());
        assertEquals(AppNavigationController.Target.ACCOUNTS, AppNavigationController.currentTarget());
    }

    @Test
    void brandLogoStaysVisibleWhenPageTitleIsHidden() throws Exception {
        Label title = runOnFxThread(() -> new Label("Channels"));
        AppHeaderNavigation navigation = runOnFxThread(() -> new AppHeaderNavigation(title));

        runOnFxThread(() -> {
            navigation.setTitleVisible(false);
            return null;
        });

        Node mark = runOnFxThread(() -> findNodeWithStyleClass(navigation, "app-header-brand-mark"));
        assertTrue(mark != null);
        assertTrue(runOnFxThread(mark::isVisible));
        assertTrue(runOnFxThread(mark::isManaged));
        assertFalse(runOnFxThread(title::isVisible));
        assertFalse(runOnFxThread(title::isManaged));
    }

    @Test
    void favoriteIconStaysBlackWhenNavigationButtonIsSelected() throws Exception {
        AppHeaderNavigation navigation = runOnFxThread(() -> new AppHeaderNavigation(new Label("UIPTV")));
        Button favoriteButton = runOnFxThread(() -> navigationButtons(navigation).getFirst());
        SVGPath favoriteIcon = runOnFxThread(() -> findDescendants(favoriteButton.getGraphic(), SVGPath.class).getFirst());
        Scene scene = runOnFxThread(() -> {
            favoriteButton.getStyleClass().add("app-header-nav-button-active");
            StackPane root = new StackPane(navigation);
            Scene cssScene = new Scene(root, 700, 72);
            cssScene.getStylesheets().add(AppHeaderNavigationTest.class.getResource("/application.css").toExternalForm());
            root.applyCss();
            root.layout();
            return cssScene;
        });

        assertEquals(Color.web("#111318"), runOnFxThread(favoriteIcon::getFill));
    }

    @Test
    void countBadgesUseTheAccentColorAndReadableText() throws Exception {
        AppHeaderNavigation navigation = runOnFxThread(() -> new AppHeaderNavigation(new Label("UIPTV")));
        runOnFxThread(() -> {
            navigation.updateBadgeCounts(12, 34);
            StackPane root = new StackPane(navigation);
            root.setStyle("-uiptv-accent: #34c759;");
            Scene cssScene = new Scene(root, 700, 72);
            cssScene.getStylesheets().add(AppHeaderNavigationTest.class.getResource("/application.css").toExternalForm());
            root.applyCss();
            root.layout();
            return null;
        });

        Label badge = runOnFxThread(navigation::getBookmarksBadge);
        assertEquals(Color.web("#34c759"), runOnFxThread(() ->
                badge.getBackground().getFills().getFirst().getFill()));
        assertEquals(Color.web("#111318"), runOnFxThread(badge::getTextFill));
    }

    @Test
    void navigationClickUpdatesControllerTargetEvenWhenActionDoesNotChangeTab() throws Exception {
        AtomicReference<AppNavigationController.Target> selectedTarget = new AtomicReference<>();
        EnumMap<AppNavigationController.Target, Runnable> actionsMap = new EnumMap<>(AppNavigationController.Target.class);
        actionsMap.put(AppNavigationController.Target.ACCOUNTS, () -> selectedTarget.set(AppNavigationController.Target.ACCOUNTS));
        AppNavigationController.configure(actionsMap, AppNavigationController.Target.BOOKMARKS);

        AppHeaderNavigation navigation = runOnFxThread(() -> new AppHeaderNavigation(new Label("UIPTV")));

        runOnFxThread(() -> {
            navigationButtons(navigation).get(1).fire();
            return null;
        });

        assertEquals(AppNavigationController.Target.ACCOUNTS, selectedTarget.get());
        assertEquals(AppNavigationController.Target.ACCOUNTS, AppNavigationController.currentTarget());
    }

    @Test
    void compactModeKeepsIconsButHidesLabels() throws Exception {
        AppHeaderNavigation navigation = runOnFxThread(() -> new AppHeaderNavigation(new Label("UIPTV")));

        runOnFxThread(() -> {
            navigation.setCompact(true);
            return null;
        });

        for (Button button : runOnFxThread(() -> navigationButtons(navigation))) {
            assertEquals("", runOnFxThread(button::getText));
            assertTrue(runOnFxThread(() -> button.getStyleClass().contains("app-header-nav-button-icon-only")));
        }
    }

    @Test
    void secondaryTargetsDoNotSelectMainNavigationButtons() throws Exception {
        for (AppNavigationController.Target target : List.of(
                AppNavigationController.Target.SETTINGS,
                AppNavigationController.Target.IMPORT,
                AppNavigationController.Target.LOGS
        )) {
            AppNavigationController.configure(new EnumMap<>(AppNavigationController.Target.class), target);
            AppHeaderNavigation navigation = runOnFxThread(() -> new AppHeaderNavigation(new Label("UIPTV")));

            assertFalse(runOnFxThread(() -> hasActiveNavigationButton(navigation)));
        }
    }

    @Test
    void selectionCanBeDisabledForSecondaryPageHeaders() throws Exception {
        AppNavigationController.configure(new EnumMap<>(AppNavigationController.Target.class), AppNavigationController.Target.BOOKMARKS);
        AppHeaderNavigation navigation = runOnFxThread(() -> new AppHeaderNavigation(new Label("UIPTV")));

        assertTrue(runOnFxThread(() -> hasActiveNavigationButton(navigation)));

        runOnFxThread(() -> {
            navigation.setSelectionEnabled(false);
            return null;
        });

        assertFalse(runOnFxThread(() -> hasActiveNavigationButton(navigation)));
    }

    @Test
    void previousNavigationSelectionIsClearedAfterSceneRegistration() throws Exception {
        AppNavigationController.configure(new EnumMap<>(AppNavigationController.Target.class), AppNavigationController.Target.BOOKMARKS);
        AppHeaderNavigation navigation = runOnFxThread(() -> {
            AppHeaderNavigation headerNavigation = new AppHeaderNavigation(new Label("UIPTV"));
            new Scene(headerNavigation, 800, 72);
            return headerNavigation;
        });

        assertEquals(1L, runOnFxThread(() -> activeStyleCount(navigationButtons(navigation).get(0))));

        runOnFxThread(() -> {
            AppNavigationController.setCurrentTarget(AppNavigationController.Target.ACCOUNTS);
            return null;
        });
        FxTestSupport.waitForFxEvents();

        assertEquals(List.of(0L, 1L, 0L), runOnFxThread(() -> navigationButtons(navigation).stream()
                .map(AppHeaderNavigationTest::activeStyleCount)
                .toList()));
    }

    @Test
    void notificationBadgesReflectCountsAndVisibility() throws Exception {
        AppHeaderNavigation navigation = runOnFxThread(() -> new AppHeaderNavigation(new Label("UIPTV")));

        NavigationSnapshot snapshot = applyBadgeCounts(navigation, 12, 3, false);
        assertTrue(snapshot.bookmarksBadgeVisible());
        assertEquals("12", snapshot.bookmarksBadgeText());
        assertTrue(snapshot.accountsBadgeVisible());
        assertEquals("3", snapshot.accountsBadgeText());

        snapshot = applyBadgeCounts(navigation, 1250, 15, false);
        assertTrue(snapshot.bookmarksBadgeVisible());
        assertEquals("1250", snapshot.bookmarksBadgeText());
        assertTrue(snapshot.accountsBadgeVisible());
        assertEquals("15", snapshot.accountsBadgeText());

        snapshot = applyBadgeCounts(navigation, 0, 0, false);
        assertFalse(snapshot.bookmarksBadgeVisible());
        assertEquals("", snapshot.bookmarksBadgeText());
        assertFalse(snapshot.accountsBadgeVisible());
        assertEquals("", snapshot.accountsBadgeText());
    }

    @Test
    void compactModePreservesNotificationBadgesOnIcons() throws Exception {
        AppHeaderNavigation navigation = runOnFxThread(() -> new AppHeaderNavigation(new Label("UIPTV")));

        NavigationSnapshot snapshot = applyBadgeCounts(navigation, 5, 1, true);

        assertEquals(List.of("", "", ""), snapshot.buttonTexts());
        assertTrue(snapshot.allButtonsIconOnly());

        assertTrue(snapshot.bookmarksBadgeVisible());
        assertEquals("5", snapshot.bookmarksBadgeText());
        assertTrue(snapshot.accountsBadgeVisible());
        assertEquals("1", snapshot.accountsBadgeText());
    }

    /**
     * Applies badge counts (and compact mode) and reads the resulting header state inside a single
     * FX task. The widget also refreshes badge counts asynchronously from
     * {@code BookmarkService}/{@code AccountService} and publishes them with {@code Platform.runLater},
     * so splitting the mutation from the assertions would let that refresh overwrite the values
     * under test depending on whether the database layer is already warm.
     */
    private static NavigationSnapshot applyBadgeCounts(AppHeaderNavigation navigation,
                                                       int bookmarkCount,
                                                       int accountCount,
                                                       boolean compact) throws Exception {
        return runOnFxThread(() -> {
            navigation.updateBadgeCounts(bookmarkCount, accountCount);
            navigation.setCompact(compact);
            List<Button> buttons = navigationButtons(navigation);
            return new NavigationSnapshot(
                    navigation.getBookmarksBadge().isVisible(),
                    navigation.getBookmarksBadge().getText(),
                    navigation.getAccountsBadge().isVisible(),
                    navigation.getAccountsBadge().getText(),
                    buttons.stream().map(Button::getText).toList(),
                    !buttons.isEmpty() && buttons.stream()
                            .allMatch(button -> button.getStyleClass().contains("app-header-nav-button-icon-only"))
            );
        });
    }

    private record NavigationSnapshot(
            boolean bookmarksBadgeVisible,
            String bookmarksBadgeText,
            boolean accountsBadgeVisible,
            String accountsBadgeText,
            List<String> buttonTexts,
            boolean allButtonsIconOnly
    ) {
    }

    private static List<Button> navigationButtons(AppHeaderNavigation navigation) {
        return findDescendants(navigation, Button.class).stream()
                .filter(button -> button.getStyleClass().contains("app-header-nav-button"))
                .toList();
    }

    private static <T extends Node> List<T> findDescendants(Node root, Class<T> type) {
        List<T> matches = new java.util.ArrayList<>();
        collectDescendants(root, type, matches);
        return matches;
    }

    private static <T extends Node> void collectDescendants(Node root, Class<T> type, List<T> matches) {
        if (type.isInstance(root)) {
            matches.add(type.cast(root));
        }
        if (root instanceof javafx.scene.Parent parent) {
            for (Node child : parent.getChildrenUnmodifiable()) {
                collectDescendants(child, type, matches);
            }
        }
    }

    private static boolean hasStyleClass(Node root, String styleClass) {
        if (root.getStyleClass().contains(styleClass)) {
            return true;
        }
        if (root instanceof javafx.scene.Parent parent) {
            for (Node child : parent.getChildrenUnmodifiable()) {
                if (hasStyleClass(child, styleClass)) {
                    return true;
                }
            }
        }
        return false;
    }

    private static Node findNodeWithStyleClass(Node root, String styleClass) {
        if (root.getStyleClass().contains(styleClass)) {
            return root;
        }
        if (root instanceof javafx.scene.Parent parent) {
            for (Node child : parent.getChildrenUnmodifiable()) {
                Node match = findNodeWithStyleClass(child, styleClass);
                if (match != null) {
                    return match;
                }
            }
        }
        return null;
    }

    private static boolean hasActiveNavigationButton(AppHeaderNavigation navigation) {
        return navigationButtons(navigation).stream()
                .anyMatch(button -> button.getStyleClass().contains("app-header-nav-button-active"));
    }

    private static long activeStyleCount(Button button) {
        return button.getStyleClass().stream()
                .filter("app-header-nav-button-active"::equals)
                .count();
    }
}
