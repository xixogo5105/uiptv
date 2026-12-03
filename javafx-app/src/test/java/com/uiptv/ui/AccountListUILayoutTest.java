package com.uiptv.ui;

import com.uiptv.testsupport.DbBackedUiTest;
import com.uiptv.testsupport.FxTestSupport;
import com.uiptv.model.Account;
import com.uiptv.model.Category;
import com.uiptv.model.Configuration;
import com.uiptv.service.ConfigurationService;
import com.uiptv.util.I18n;
import com.uiptv.widget.PillBar;
import com.uiptv.widget.ResponsiveCardGrid;
import javafx.beans.property.SimpleStringProperty;
import javafx.collections.FXCollections;
import javafx.collections.ObservableList;
import javafx.scene.Node;
import javafx.scene.Parent;
import javafx.scene.Scene;
import javafx.scene.control.Button;
import javafx.scene.control.Labeled;
import javafx.scene.control.ToggleButton;
import javafx.scene.layout.FlowPane;
import javafx.scene.layout.GridPane;
import javafx.scene.layout.HBox;
import javafx.scene.layout.Region;
import javafx.scene.layout.StackPane;
import javafx.scene.layout.VBox;
import javafx.scene.shape.SVGPath;
import javafx.scene.text.Text;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.util.ArrayList;
import java.util.List;
import java.util.Objects;
import java.util.stream.IntStream;

import static com.uiptv.testsupport.FxTestSupport.runOnFxThread;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

class AccountListUILayoutTest extends DbBackedUiTest {
    @BeforeAll
    static void setUpJavaFx() throws Exception {
        FxTestSupport.initJavaFx();
    }

    @Test
    void normalAccountGridUsesWiderResponsiveCardsOnFullWidthScreens() throws Exception {
        double cardWidth = runOnFxThread(() -> {
            AccountListUI ui = new AccountListUI(null, null);
            ResponsiveCardGrid<AccountListUI.AccountItem> grid = accountGrid(ui);
            grid.setSingleColumn(false);
            grid.setItems(FXCollections.observableArrayList(IntStream.range(0, 10)
                    .mapToObj(AccountListUILayoutTest::accountItem)
                    .toList()));
            grid.resize(1810, 500);
            grid.layout();
            return firstCard(grid).getPrefWidth();
        });

        assertTrue(cardWidth >= 340, "Expected full-width account cards to be wide enough for about five columns");
        assertTrue(cardWidth <= 365, "Expected full-width account cards to remain responsive rather than fixed oversized cards");
    }

    @Test
    void plainTextAccountGridKeepsResponsiveMultiColumnLayout() throws Exception {
        double cardWidth = runOnFxThread(() -> {
            setThumbnailsEnabled(false);
            AccountListUI ui = new AccountListUI(null, null);
            ResponsiveCardGrid<AccountListUI.AccountItem> grid = accountGrid(ui);
            grid.setItems(FXCollections.observableArrayList(IntStream.range(0, 10)
                    .mapToObj(AccountListUILayoutTest::accountItem)
                    .toList()));
            grid.resize(1810, 500);
            grid.layout();
            return firstCard(grid).getPrefWidth();
        });

        assertTrue(cardWidth >= 300,
                "Expected plain-text account cards to respect the configured minimum card width");
        assertTrue(cardWidth <= 430,
                "Expected plain-text account cards to respect the configured maximum card width");
    }

    @Test
    void accountCardShowsCompactExpiryAfterAccountTypeWithExpiryColor() throws Exception {
        AccountExpiryCardSnapshot snapshot = runOnFxThread(() -> {
            setThumbnailsEnabled(true);
            AccountListUI ui = new AccountListUI(null, null);
            masterAccountItems(ui).setAll(new AccountListUI.AccountItem(
                    new SimpleStringProperty("Account With Expiry"),
                    new SimpleStringProperty("1"),
                    new SimpleStringProperty("STALKER_PORTAL"),
                    false,
                    0,
                    12,
                    100,
                    "12 Sep 26",
                    AccountInfoUiUtil.ExpiryState.WARNING
            ));
            invokeApplyAccountOrdering(ui);
            ResponsiveCardGrid<AccountListUI.AccountItem> grid = accountGrid(ui);
            grid.resize(430, 500);
            grid.layout();

            Region card = firstCard(grid);
            Node typeLine = findByStyle(card, "account-card-type");
            Node title = findByStyle(card, "account-card-title");
            Text expiryDate = (Text) findByStyle(card, "account-card-expiry-date");
            Text expirySignal = (Text) findByStyle(card, "account-card-expiry-signal");
            boolean signalPrecedesTitle = title.getParent().getChildrenUnmodifiable().indexOf(expirySignal)
                    < title.getParent().getChildrenUnmodifiable().indexOf(title);
            return new AccountExpiryCardSnapshot(
                    joinedText(typeLine),
                    expiryDate.getText(),
                    expiryDate.getStyle(),
                    expirySignal.getText(),
                    expirySignal.getStyle(),
                    signalPrecedesTitle
            );
        });

        assertEquals("Stalker Portal (12 Sep 26)", snapshot.typeLineText());
        assertEquals("12 Sep 26", snapshot.expiryDateText());
        assertTrue(snapshot.expiryDateStyle().isEmpty(), "Date color should come from the theme text stylesheet");
        assertEquals("●", snapshot.expirySignalText());
        assertTrue(snapshot.expirySignalStyle().contains(AccountInfoUiUtil.colorForExpiry(AccountInfoUiUtil.ExpiryState.WARNING)));
        assertTrue(snapshot.expirySignalStyle().contains("1.25em"));
        assertTrue(snapshot.signalPrecedesTitle(), "Expiry signal should appear before the title on the first line");
    }

    @Test
    void embeddedAccountToolbarUsesPillBarAndQuietAddButton() throws Exception {
        ToolbarSnapshot snapshot = runOnFxThread(() -> {
            AccountListUI ui = new AccountListUI(null, null);
            return new ToolbarSnapshot(
                    controlAccessibleTexts(ui),
                    containsStyleClass(ui, "account-footer"),
                    containsStyleClass(ui, "uiptv-pill-bar"),
                    directChildHasStyle(ui, "account-toolbar", "uiptv-pill-bar"),
                    toolbarHasLeadingSpacer(ui),
                    containsStyleClass(ui, "list-toolbar-actions"),
                    containsStyleClass(ui, "list-toolbar-sort-menu"),
                    containsStyleClass(ui, "list-toolbar-action-button"),
                    labeledTextByStyle(ui, "list-toolbar-sort-menu"),
                    labeledHasGraphicByStyle(ui, "list-toolbar-sort-menu"),
                    labeledTextByStyle(ui, "list-toolbar-action-button"),
                    labeledHasGraphicByStyle(ui, "list-toolbar-action-button"),
                    labeledGraphicHasStyleByStyle(ui, "list-toolbar-action-button", "list-toolbar-add-icon")
            );
        });

        assertTrue(snapshot.accessibleTexts().contains(I18n.tr("autoSort") + ": " + I18n.tr("autoSortDefault")));
        assertTrue(snapshot.accessibleTexts().contains(I18n.tr("autoNewAccount")));
        assertTrue(snapshot.hasFilterPillBar());
        assertTrue(snapshot.filterPillBarIsInToolbar());
        assertTrue(snapshot.toolbarHasLeadingSpacer());
        assertTrue(snapshot.hasToolbarActions());
        assertTrue(snapshot.hasSortDropdown());
        assertTrue(snapshot.hasQuietActionButton());
        assertEquals("Default", snapshot.sortDropdownText());
        assertTrue(snapshot.sortDropdownHasGraphic());
        assertEquals(I18n.tr("autoAdd"), snapshot.addButtonText());
        assertTrue(snapshot.addButtonHasGraphic());
        assertTrue(snapshot.hasAddIcon());
        assertFalse(snapshot.hasFooter());
    }

    @Test
    void desktopAccountFiltersShowPinnedIconAndFilterPinnedAccounts() throws Exception {
        AccountFilterSnapshot snapshot = runOnFxThread(() -> {
            AccountListUI ui = new AccountListUI(null, null);
            PillBar<?> pillBar = accountTypePillBar(ui);
            FlowPane pillsContainer = (FlowPane) pillBar.getChildren().getFirst();
            List<ToggleButton> pills = pillsContainer.getChildren().stream()
                    .map(ToggleButton.class::cast)
                    .toList();
            List<String> labels = pills.stream().map(ToggleButton::getText).toList();
            Node pinnedGraphic = pills.get(1).getGraphic();
            boolean pinnedGraphicUsesPinGlyph = pinnedGraphic instanceof StackPane wrapper
                    && wrapper.getStyleClass().contains("account-filter-pin-icon")
                    && wrapper.getChildren().stream().anyMatch(child -> child instanceof SVGPath glyph
                            && glyph.getStyleClass().contains("account-pin-glyph"));

            masterAccountItems(ui).setAll(
                    accountItem("Pinned account", "1", true, 0),
                    accountItem("Unpinned account", "2", false, 1)
            );
            setPillBarSelection(pillBar, pills.get(1).getUserData());
            invokeApplyAccountOrdering(ui);
            List<String> filteredNames = accountGrid(ui).getItems().stream()
                    .map(AccountListUI.AccountItem::getAccountName)
                    .toList();
            return new AccountFilterSnapshot(labels, pinnedGraphicUsesPinGlyph, filteredNames);
        });

        assertEquals(List.of(I18n.tr("commonAll"), I18n.tr("accountFilterPinned"), "Stalker", "Xtreme", "M3U"),
                snapshot.labels());
        assertTrue(snapshot.pinnedGraphicUsesPinGlyph());
        assertEquals(List.of("Pinned account"), snapshot.filteredAccountNames());
    }

    @Test
    void leadingManageAccountContentLivesBelowPageHeader() throws Exception {
        List<Boolean> layout = runOnFxThread(() -> {
            AccountListUI ui = new AccountListUI(null, null);
            VBox dock = new VBox();
            dock.getStyleClass().add("manage-account-dock");

            ui.setLeadingBodyContent(dock);

            VBox pageContainer = pageContainer(ui);
            HBox bodyLayout = bodyLayout(ui);
            return List.of(
                    pageContainer.getChildren().getFirst().getStyleClass().contains("uiptv-page-header"),
                    pageContainer.getChildren().get(1) == bodyLayout,
                    bodyLayout.getChildren().getFirst() == dock,
                    bodyLayout.getChildren().get(1).getStyleClass().contains("account-body")
            );
        });

        assertTrue(layout.get(0));
        assertTrue(layout.get(1));
        assertTrue(layout.get(2));
        assertTrue(layout.get(3));
    }

    @Test
    void accountBrowserColumnsUseCompactCardGap() throws Exception {
        List<Double> spacing = runOnFxThread(() -> {
            AccountListUI ui = new AccountListUI(null, null);
            return List.of(bodyLayout(ui).getSpacing(), browserLayout(ui).getSpacing());
        });

        assertEquals(4.0, spacing.get(0), 0.01);
        assertEquals(4.0, spacing.get(1), 0.01);
    }

    @Test
    void accountToolbarKeepsSpacingBetweenFilterPillBarAndActionsAfterCss() throws Exception {
        double spacing = runOnFxThread(() -> {
            AccountListUI ui = new AccountListUI(null, null);
            Scene scene = new Scene(ui, 520, 720);
            scene.getStylesheets().add(Objects.requireNonNull(
                    AccountListUILayoutTest.class.getResource("/application.css")
            ).toExternalForm());
            ui.applyCss();

            Node toolbar = findByStyle(ui, "account-toolbar");
            return toolbar instanceof VBox vBox ? vBox.getSpacing() : -1.0;
        });

        assertEquals(8.0, spacing, 0.01);
    }

    @Test
    void accountToolbarStacksFilterAndActionsWhenInlineWidthIsConstrained() throws Exception {
        List<Boolean> layout = runOnFxThread(() -> {
            AccountListUI ui = new AccountListUI(null, null);
            Scene scene = new Scene(ui, 320, 720);
            scene.getStylesheets().add(Objects.requireNonNull(
                    AccountListUILayoutTest.class.getResource("/application.css")
            ).toExternalForm());
            ui.applyCss();
            ui.resize(320, 720);
            ui.layout();
            ui.layout();

            Node toolbar = findByStyle(ui, "account-toolbar");
            Parent parent = (Parent) toolbar;
            return List.of(
                    parent.getChildrenUnmodifiable().size() == 2,
                    parent.getChildrenUnmodifiable().get(0).getStyleClass().contains("uiptv-pill-bar"),
                    parent.getChildrenUnmodifiable().get(1).getStyleClass().contains("list-toolbar-actions")
            );
        });

        assertTrue(layout.get(0));
        assertTrue(layout.get(1));
        assertTrue(layout.get(2));
    }

    @Test
    void accountToolbarKeepsFilterSortAndNewAccountInlineAtCompactCardWidth() throws Exception {
        List<Boolean> layout = runOnFxThread(() -> {
            AccountListUI ui = new AccountListUI(null, null);
            Scene scene = new Scene(ui, 430, 720);
            scene.getStylesheets().add(Objects.requireNonNull(
                    AccountListUILayoutTest.class.getResource("/application.css")
            ).toExternalForm());
            ui.applyCss();
            ui.resize(430, 720);
            ui.layout();
            ui.layout();

            Node toolbar = findByStyle(ui, "account-toolbar");
            Parent toolbarParent = (Parent) toolbar;
            Node inlineRow = toolbarParent.getChildrenUnmodifiable().getFirst();
            Parent inlineParent = (Parent) inlineRow;
            return List.of(
                    toolbarParent.getChildrenUnmodifiable().size() == 1,
                    inlineRow instanceof HBox,
                    inlineParent.getChildrenUnmodifiable().getFirst().getStyleClass().contains("uiptv-pill-bar"),
                    inlineParent.getChildrenUnmodifiable().get(1).getStyleClass().contains("list-toolbar-actions")
            );
        });

        assertTrue(layout.get(0));
        assertTrue(layout.get(1));
        assertTrue(layout.get(2));
        assertTrue(layout.get(3));
    }

    @Test
    void accountPillBarKeepsWrappedDrawerTabsInsideBackground() throws Exception {
        List<Double> heights = runOnFxThread(() -> {
            AccountListUI ui = new AccountListUI(null, null);
            Scene scene = new Scene(ui, 520, 720);
            scene.getStylesheets().add(Objects.requireNonNull(
                    AccountListUILayoutTest.class.getResource("/application.css")
            ).toExternalForm());
            ui.applyCss();

            Region pillBar = (Region) findByStyle(ui, "uiptv-pill-bar");
            ui.resize(1800, 720);
            ui.layout();
            ui.layout();
            double wideHeight = pillBar.getHeight();

            ui.resize(520, 720);
            ui.layout();
            ui.layout();
            double normalLayoutHeight = pillBar.getHeight();

            invokeSetAccountBrowserCompact(ui, true);
            ui.applyCss();
            ui.resize(520, 720);
            ui.layout();
            ui.layout();
            double compactHeight = pillBar.getHeight();

            ui.setMediaDrawerMode(true);
            ui.applyCss();
            ui.resize(520, 720);
            ui.layout();
            ui.layout();
            double drawerLayoutHeight = pillBar.getHeight();

            firePillByText(pillBar, "M3U8 URL");
            ui.applyCss();
            ui.layout();
            ui.layout();
            double afterSelectionHeight = pillBar.getHeight();
            Region content = (Region) findByStyle(pillBar, "uiptv-pill-bar-content");

            return List.of(
                    wideHeight,
                    normalLayoutHeight,
                    compactHeight,
                    drawerLayoutHeight,
                    afterSelectionHeight,
                    content.getBoundsInParent().getMaxY()
            );
        });

        assertEquals(40, heights.get(0), 0.01);
        assertEquals(44, heights.get(1), 0.01);
        assertEquals(44, heights.get(2), 0.01);
        assertEquals(44, heights.get(3), 0.01);
        assertEquals(44, heights.get(4), 0.01);
    }

    @Test
    void accountSortModesKeepPinnedDefaultAndSortName() throws Exception {
        List<List<String>> orders = runOnFxThread(() -> {
            AccountListUI ui = new AccountListUI(null, null);
            masterAccountItems(ui).setAll(
                    accountItem("Bravo", "2", false, 0),
                    accountItem("Pinned", "3", true, 1),
                    accountItem("Alpha", "1", false, 2)
            );

            invokeApplyAccountOrdering(ui);
            List<String> defaultOrder = accountGrid(ui).getItems().stream().map(AccountListUI.AccountItem::getAccountName).toList();
            setAccountSortMode(ui, "ASCENDING");
            List<String> ascending = accountGrid(ui).getItems().stream().map(AccountListUI.AccountItem::getAccountName).toList();
            setAccountSortMode(ui, "DESCENDING");
            List<String> descending = accountGrid(ui).getItems().stream().map(AccountListUI.AccountItem::getAccountName).toList();
            setAccountSortMode(ui, "DEFAULT");
            List<String> defaultAgain = accountGrid(ui).getItems().stream().map(AccountListUI.AccountItem::getAccountName).toList();

            return List.of(defaultOrder, ascending, descending, defaultAgain);
        });

        assertEquals(List.of("Pinned", "Bravo", "Alpha"), orders.get(0));
        assertEquals(List.of("Alpha", "Bravo", "Pinned"), orders.get(1));
        assertEquals(List.of("Pinned", "Bravo", "Alpha"), orders.get(2));
        assertEquals(List.of("Pinned", "Bravo", "Alpha"), orders.get(3));
    }

    @Test
    void activeBrowserSearchFiltersAccountsAndBrowser() throws Exception {
        BrowserSearchClearSnapshot snapshot = runOnFxThread(() -> {
            AccountListUI ui = new AccountListUI(null, null);
            RecordingCategoryListUI activeBrowser = new RecordingCategoryListUI();
            setActiveCategoryListUI(ui, activeBrowser);
            masterAccountItems(ui).setAll(
                    accountItem("Sports Account", "1", false, 0),
                    accountItem("Movies Account", "2", false, 1),
                    accountItem("News Account", "3", false, 2)
            );
            invokeApplyAccountOrdering(ui);
            switchHeaderSearchMode(ui, "ACTIVE_BROWSER", false);

            ui.table.getTextField().setText("movies");
            invokeApplyAccountOrdering(ui);

            return new BrowserSearchClearSnapshot(
                    accountGrid(ui).getItems().stream()
                            .map(AccountListUI.AccountItem::getAccountName)
                            .toList(),
                    List.copyOf(activeBrowser.queries)
            );
        });

        assertEquals(List.of("Movies Account"), snapshot.visibleAccounts());
        assertEquals("movies", snapshot.browserQueries().getLast());
    }

    @Test
    void clearingBrowserHeaderSearchFromNestedViewRestoresAccountList() throws Exception {
        BrowserSearchClearSnapshot snapshot = runOnFxThread(() -> {
            AccountListUI ui = new AccountListUI(null, null);
            RecordingCategoryListUI activeBrowser = new RecordingCategoryListUI();
            setActiveCategoryListUI(ui, activeBrowser);
            masterAccountItems(ui).setAll(
                    accountItem("Sports Account", "1", false, 0),
                    accountItem("Movies Account", "2", false, 1),
                    accountItem("News Account", "3", false, 2)
            );
            invokeApplyAccountOrdering(ui);
            switchHeaderSearchMode(ui, "ACTIVE_BROWSER", false);

            ui.table.getTextField().setText("movies");
            replaceBrowserHeaderSearchText(ui, "");

            return new BrowserSearchClearSnapshot(
                    accountGrid(ui).getItems().stream()
                            .map(AccountListUI.AccountItem::getAccountName)
                            .toList(),
                    List.copyOf(activeBrowser.queries)
            );
        });

        assertEquals(List.of("Sports Account", "Movies Account", "News Account"), snapshot.visibleAccounts());
        assertEquals("", snapshot.browserQueries().getLast());
    }

    @Test
    void compactAccountBrowserUsesSingleLineRowsEvenWhenThumbnailsEnabled() throws Exception {
        AccountRowSnapshot snapshot = runOnFxThread(() -> {
            setThumbnailsEnabled(true);
            AccountListUI ui = new AccountListUI(null, null);
            masterAccountItems(ui).setAll(accountItem("A very long account title", "1", false, 0));
            invokeApplyAccountOrdering(ui);
            invokeSetAccountBrowserCompact(ui, true);
            ResponsiveCardGrid<AccountListUI.AccountItem> grid = accountGrid(ui);
            grid.resize(430, 500);
            grid.layout();

            Region card = firstCard(grid);
            return new AccountRowSnapshot(
                    card.getStyleClass().contains("plain-text-row-card"),
                    card instanceof HBox,
                    ((Parent) card).getChildrenUnmodifiable().size(),
                    containsStyleClass(card, "account-card-type"),
                    containsStyleClass(card, "account-card-metrics"),
                    containsStyleClass(card, "account-card-menu-button"),
                    card.getMinHeight()
            );
        });

        assertTrue(snapshot.plainTextRow());
        assertTrue(snapshot.singleLineContainer());
        assertEquals(2, snapshot.childCount());
        assertFalse(snapshot.hasAccountType());
        assertFalse(snapshot.hasAccountMetrics());
        assertTrue(snapshot.hasAccountMenu());
        assertEquals(42, snapshot.minHeight(), 0.01);
    }

    @Test
    void activeAccountBrowserUsesSinglePaneAtMinimumWidthAndRestoresSplitWhenWide() throws Exception {
        AccountBrowserResponsiveSnapshot snapshot = runOnFxThread(() -> {
            AccountListUI ui = new AccountListUI(null, null);
            RecordingCategoryListUI activeBrowser = new RecordingCategoryListUI();
            StackPane root = new StackPane(ui);
            new Scene(root, 900, 720);
            root.resize(900, 720);
            ui.resize(900, 720);
            root.layout();
            ui.layout();

            invokeShowAccountBrowser(ui, activeBrowser);
            HBox splitLayout = browserLayout(ui);

            root.resize(480, 720);
            ui.resize(480, 720);
            root.layout();
            ui.layout();
            boolean minimumUsesSinglePane = currentContent(ui) == activeBrowser
                    && embeddedContainer(ui).getChildren().contains(activeBrowser);

            root.resize(900, 720);
            ui.resize(900, 720);
            root.layout();
            ui.layout();

            return new AccountBrowserResponsiveSnapshot(
                    minimumUsesSinglePane,
                    currentContent(ui) == splitLayout,
                    splitLayout.getChildren().contains(listView(ui)),
                    splitLayout.getChildren().contains(activeBrowser)
            );
        });

        assertTrue(snapshot.minimumUsesSinglePane());
        assertTrue(snapshot.wideUsesSplitLayout());
        assertTrue(snapshot.wideSplitContainsAccountList());
        assertTrue(snapshot.wideSplitContainsBrowser());
    }

    @Test
    void exclusiveLeadingContentPreservesHiddenActiveBrowserState() throws Exception {
        HiddenBrowserSnapshot snapshot = runOnFxThread(() -> {
            AccountListUI ui = new AccountListUI(null, null);
            StackPane root = new StackPane(ui);
            new Scene(root, 1200, 720);
            root.resize(1200, 720);
            ui.resize(1200, 720);
            root.layout();
            ui.layout();

            Account account = new Account();
            account.setAccountName("Account");
            account.setAction(Account.AccountAction.itv);
            CategoryListUI activeBrowser = new CategoryListUI(account);
            activeBrowser.setItems(List.of(
                    category("uk", "UK"),
                    category("sports", "Sports")
            ));
            invokeShowAccountBrowser(ui, activeBrowser);
            int initialCards = categoryCardList(activeBrowser).getChildren().size();

            StackPane leadingContent = new StackPane();
            leadingContent.setVisible(true);
            leadingContent.setManaged(true);
            ui.setLeadingBodyContent(leadingContent);
            ui.setLeadingBodyContentExclusive(true);
            root.layout();
            ui.layout();

            return new HiddenBrowserSnapshot(ui, activeBrowser, initialCards);
        });

        FxTestSupport.waitForFxEvents();

        int hiddenCards = runOnFxThread(() -> categoryCardList(snapshot.activeBrowser()).getChildren().size());
        int restoredCards = runOnFxThread(() -> {
            snapshot.ui().setLeadingBodyContentExclusive(false);
            snapshot.ui().layout();
            return categoryCardList(snapshot.activeBrowser()).getChildren().size();
        });

        assertEquals(snapshot.initialCards(), hiddenCards);
        assertEquals(snapshot.initialCards(), restoredCards);

        runOnFxThread(() -> {
            snapshot.ui().showAccountListView();
            return null;
        });
    }

    @Test
    void categoryDetailCloseReturnsToAccountsAfterDrawerResizeOnOneClick() throws Exception {
        runOnFxThread(() -> {
            AccountListUI ui = new AccountListUI(null, null);
            Account account = new Account();
            account.setAccountName("Account");
            account.setAction(Account.AccountAction.itv);
            CategoryListUI categories = new CategoryListUI(account);
            ChannelListUI channels = new ChannelListUI(account, "Sports", "sports", Account.AccountAction.itv);
            try {
                categories.setCloseHandler(ui::showAccountListView);
                invokeShowAccountBrowser(ui, categories);
                showCategoryDetailView(categories, channels, "Sports");

                ui.setMediaDrawerMode(true);
                categoryDetailCloseButton(categories).fire();

                assertEquals(listView(ui), currentContent(ui));
                assertEquals(List.of(listView(ui)), embeddedContainer(ui).getChildren());
            } finally {
                categories.dispose();
                channels.dispose();
            }
            return null;
        });
    }

    @SuppressWarnings("unchecked")
    private static ResponsiveCardGrid<AccountListUI.AccountItem> accountGrid(AccountListUI ui) throws Exception {
        Field field = AccountListUI.class.getDeclaredField("accountGrid");
        field.setAccessible(true);
        return (ResponsiveCardGrid<AccountListUI.AccountItem>) field.get(ui);
    }

    private static PillBar<?> accountTypePillBar(AccountListUI ui) throws Exception {
        Field field = AccountListUI.class.getDeclaredField("accountTypePillBar");
        field.setAccessible(true);
        return (PillBar<?>) field.get(ui);
    }

    @SuppressWarnings({"rawtypes", "unchecked"})
    private static void setPillBarSelection(PillBar<?> pillBar, Object item) {
        ((PillBar) pillBar).setSelectedItem(item);
    }

    private static Region firstCard(ResponsiveCardGrid<?> grid) {
        GridPane cardPane = (GridPane) grid.getChildren().getFirst();
        return (Region) cardPane.getChildren().getFirst();
    }

    @SuppressWarnings("unchecked")
    private static ObservableList<AccountListUI.AccountItem> masterAccountItems(AccountListUI ui) throws Exception {
        Field field = AccountListUI.class.getDeclaredField("masterAccountItems");
        field.setAccessible(true);
        return (ObservableList<AccountListUI.AccountItem>) field.get(ui);
    }

    private static void invokeApplyAccountOrdering(AccountListUI ui) throws Exception {
        var method = AccountListUI.class.getDeclaredMethod("applyAccountOrdering");
        method.setAccessible(true);
        method.invoke(ui);
    }

    private static void setAccountSortMode(AccountListUI ui, String sortModeName) throws Exception {
        Object sortMode = accountSortMode(sortModeName);
        var method = AccountListUI.class.getDeclaredMethod("setAccountSortMode", sortMode.getClass());
        method.setAccessible(true);
        method.invoke(ui, sortMode);
    }

    private static void switchHeaderSearchMode(AccountListUI ui, String searchModeName, boolean resetBrowserSearch) throws Exception {
        Object searchMode = headerSearchMode(searchModeName);
        var method = AccountListUI.class.getDeclaredMethod("switchHeaderSearchMode", searchMode.getClass(), boolean.class);
        method.setAccessible(true);
        method.invoke(ui, searchMode, resetBrowserSearch);
    }

    private static void replaceBrowserHeaderSearchText(AccountListUI ui, String text) throws Exception {
        var method = AccountListUI.class.getDeclaredMethod("replaceBrowserHeaderSearchText", String.class);
        method.setAccessible(true);
        method.invoke(ui, text);
    }

    private static void setActiveCategoryListUI(AccountListUI ui, CategoryListUI categoryListUI) throws Exception {
        Field field = AccountListUI.class.getDeclaredField("activeCategoryListUI");
        field.setAccessible(true);
        field.set(ui, categoryListUI);
    }

    private static void invokeSetAccountBrowserCompact(AccountListUI ui, boolean compact) throws Exception {
        var method = AccountListUI.class.getDeclaredMethod("setAccountBrowserCompact", boolean.class);
        method.setAccessible(true);
        method.invoke(ui, compact);
    }

    private static void invokeShowAccountBrowser(AccountListUI ui, CategoryListUI categoryListUI) throws Exception {
        Method method = AccountListUI.class.getDeclaredMethod("showAccountBrowser", CategoryListUI.class);
        method.setAccessible(true);
        method.invoke(ui, categoryListUI);
    }

    private static void showCategoryDetailView(CategoryListUI ui, ChannelListUI channelListUI, String title) throws Exception {
        Method method = CategoryListUI.class.getDeclaredMethod("showDetailView", ChannelListUI.class, String.class);
        method.setAccessible(true);
        method.invoke(ui, channelListUI, title);
    }

    private static Button categoryDetailCloseButton(CategoryListUI ui) throws Exception {
        Field field = CategoryListUI.class.getDeclaredField("detailCloseButton");
        field.setAccessible(true);
        return (Button) field.get(ui);
    }

    private static Category category(String id, String title) {
        Category category = new Category();
        category.setDbId(id);
        category.setCategoryId(id);
        category.setTitle(title);
        return category;
    }

    private static GridPane categoryCardList(CategoryListUI ui) throws Exception {
        Field field = CategoryListUI.class.getDeclaredField("categoryCardGrid");
        field.setAccessible(true);
        ResponsiveCardGrid<?> grid = (ResponsiveCardGrid<?>) field.get(ui);
        return (GridPane) grid.getChildren().getFirst();
    }

    private static Node currentContent(AccountListUI ui) throws Exception {
        Field field = AccountListUI.class.getDeclaredField("currentContent");
        field.setAccessible(true);
        return (Node) field.get(ui);
    }

    private static HBox browserLayout(AccountListUI ui) throws Exception {
        Field field = AccountListUI.class.getDeclaredField("browserLayout");
        field.setAccessible(true);
        return (HBox) field.get(ui);
    }

    private static HBox bodyLayout(AccountListUI ui) throws Exception {
        Field field = AccountListUI.class.getDeclaredField("bodyLayout");
        field.setAccessible(true);
        return (HBox) field.get(ui);
    }

    private static VBox pageContainer(AccountListUI ui) throws Exception {
        Field field = AccountListUI.class.getDeclaredField("pageContainer");
        field.setAccessible(true);
        return (VBox) field.get(ui);
    }

    private static VBox embeddedContainer(AccountListUI ui) throws Exception {
        Field field = AccountListUI.class.getDeclaredField("embeddedContainer");
        field.setAccessible(true);
        return (VBox) field.get(ui);
    }

    private static VBox listView(AccountListUI ui) throws Exception {
        Field field = AccountListUI.class.getDeclaredField("listView");
        field.setAccessible(true);
        return (VBox) field.get(ui);
    }

    private static void setThumbnailsEnabled(boolean enabled) {
        Configuration configuration = ConfigurationService.getInstance().read();
        configuration.setEnableThumbnails(enabled);
        ConfigurationService.getInstance().save(configuration);
        ThumbnailAwareUI.notifyThumbnailModeChanged(enabled);
    }

    @SuppressWarnings({"rawtypes", "unchecked"})
    private static Object accountSortMode(String sortModeName) throws Exception {
        Class enumClass = Class.forName("com.uiptv.ui.AccountListUI$AccountSortMode");
        return Enum.valueOf(enumClass, sortModeName);
    }

    @SuppressWarnings({"rawtypes", "unchecked"})
    private static Object headerSearchMode(String searchModeName) throws Exception {
        Class enumClass = Class.forName("com.uiptv.ui.AccountListUI$HeaderSearchMode");
        return Enum.valueOf(enumClass, searchModeName);
    }

    private static List<String> controlAccessibleTexts(Node root) {
        List<String> values = new ArrayList<>();
        collectControlAccessibleTexts(root, values);
        return values;
    }

    private static void collectControlAccessibleTexts(Node node, List<String> values) {
        if (node instanceof Labeled labeled && labeled.getAccessibleText() != null) {
            values.add(labeled.getAccessibleText());
        }
        if (node instanceof Parent parent) {
            for (Node child : parent.getChildrenUnmodifiable()) {
                collectControlAccessibleTexts(child, values);
            }
        }
    }

    private static boolean containsStyleClass(Node node, String styleClass) {
        if (node.getStyleClass().contains(styleClass)) {
            return true;
        }
        if (node instanceof Parent parent) {
            for (Node child : parent.getChildrenUnmodifiable()) {
                if (containsStyleClass(child, styleClass)) {
                    return true;
                }
            }
        }
        return false;
    }

    private static String joinedText(Node node) {
        List<String> values = new ArrayList<>();
        collectText(node, values);
        return String.join("", values);
    }

    private static void collectText(Node node, List<String> values) {
        if (node instanceof Text text) {
            values.add(text.getText());
            return;
        }
        if (node instanceof Parent parent) {
            for (Node child : parent.getChildrenUnmodifiable()) {
                collectText(child, values);
            }
        }
    }

    private static String labeledTextByStyle(Node root, String styleClass) {
        Node node = findByStyle(root, styleClass);
        return node instanceof Labeled labeled ? labeled.getText() : "";
    }

    private static boolean labeledHasGraphicByStyle(Node root, String styleClass) {
        Node node = findByStyle(root, styleClass);
        return node instanceof Labeled labeled && labeled.getGraphic() != null;
    }

    private static boolean labeledGraphicHasStyleByStyle(Node root, String styleClass, String graphicStyleClass) {
        Node node = findByStyle(root, styleClass);
        return node instanceof Labeled labeled
                && labeled.getGraphic() != null
                && labeled.getGraphic().getStyleClass().contains(graphicStyleClass);
    }

    private static boolean directChildHasStyle(Node root, String parentStyleClass, String childStyleClass) {
        Node node = findByStyle(root, parentStyleClass);
        if (!(node instanceof Parent parent)) {
            return false;
        }
        return parent.getChildrenUnmodifiable().stream()
                .anyMatch(child -> child.getStyleClass().contains(childStyleClass));
    }

    private static boolean toolbarHasLeadingSpacer(Node root) {
        Node node = findByStyle(root, "list-toolbar-actions");
        if (!(node instanceof Parent parent) || parent.getChildrenUnmodifiable().isEmpty()) {
            return false;
        }
        Node first = parent.getChildrenUnmodifiable().getFirst();
        return first instanceof Region && first.getStyleClass().isEmpty();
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

    private static boolean firePillByText(Node node, String text) {
        if (node instanceof ToggleButton toggleButton && Objects.equals(toggleButton.getText(), text)) {
            toggleButton.fire();
            return true;
        }
        if (node instanceof Parent parent) {
            for (Node child : parent.getChildrenUnmodifiable()) {
                if (firePillByText(child, text)) {
                    return true;
                }
            }
        }
        return false;
    }

    private static AccountListUI.AccountItem accountItem(int index) {
        return accountItem("Account " + index, String.valueOf(index), false, index);
    }

    private static AccountListUI.AccountItem accountItem(String name, String id, boolean pinned, int originalOrder) {
        return new AccountListUI.AccountItem(
                new SimpleStringProperty(name),
                new SimpleStringProperty(id),
                new SimpleStringProperty("XTREME_API"),
                pinned,
                originalOrder,
                12,
                100
        );
    }

    private record ToolbarSnapshot(List<String> accessibleTexts,
                                   boolean hasFooter,
                                   boolean hasFilterPillBar,
                                   boolean filterPillBarIsInToolbar,
                                   boolean toolbarHasLeadingSpacer,
                                   boolean hasToolbarActions,
                                   boolean hasSortDropdown,
                                   boolean hasQuietActionButton,
                                   String sortDropdownText,
                                   boolean sortDropdownHasGraphic,
                                   String addButtonText,
                                   boolean addButtonHasGraphic,
                                   boolean hasAddIcon) {
    }

    private record AccountRowSnapshot(
            boolean plainTextRow,
            boolean singleLineContainer,
            int childCount,
            boolean hasAccountType,
            boolean hasAccountMetrics,
            boolean hasAccountMenu,
            double minHeight
    ) {
    }

    private record AccountExpiryCardSnapshot(String typeLineText, String expiryDateText, String expiryDateStyle,
                                             String expirySignalText, String expirySignalStyle,
                                             boolean signalPrecedesTitle) {
    }

    private record AccountFilterSnapshot(List<String> labels, boolean pinnedGraphicUsesPinGlyph,
                                         List<String> filteredAccountNames) {
    }

    private record BrowserSearchClearSnapshot(List<String> visibleAccounts, List<String> browserQueries) {
    }

    private record AccountBrowserResponsiveSnapshot(
            boolean minimumUsesSinglePane,
            boolean wideUsesSplitLayout,
            boolean wideSplitContainsAccountList,
            boolean wideSplitContainsBrowser
    ) {
    }

    private record HiddenBrowserSnapshot(
            AccountListUI ui,
            CategoryListUI activeBrowser,
            int initialCards
    ) {
    }

    private static final class RecordingCategoryListUI extends CategoryListUI {
        private final List<String> queries = new ArrayList<>();

        private RecordingCategoryListUI() {
            super(new Account());
        }

        @Override
        public void setSearchQuery(String searchText) {
            queries.add(searchText == null ? "" : searchText);
        }
    }
}
