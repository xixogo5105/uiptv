package com.uiptv.ui;

import com.uiptv.ui.util.UiI18n;
import com.uiptv.util.I18n;
import com.uiptv.model.Account;
import com.uiptv.model.AccountMediaContext;
import com.uiptv.service.ConfigurationService;
import com.uiptv.shared.EpisodeList;
import com.uiptv.widget.LoadingStateView;
import com.uiptv.widget.PillBar;
import com.uiptv.widget.PlayingCardIndicator;
import javafx.application.Platform;
import javafx.geometry.Bounds;
import javafx.geometry.Insets;
import javafx.geometry.Pos;
import javafx.scene.control.Button;
import javafx.scene.control.ContextMenu;
import javafx.scene.control.Label;
import javafx.scene.control.MenuButton;
import javafx.scene.control.MenuItem;
import javafx.scene.control.OverrunStyle;
import javafx.scene.control.ScrollPane;
import javafx.scene.control.SeparatorMenuItem;
import javafx.scene.control.TextInputControl;
import com.uiptv.widget.PlayMenuButton;
import javafx.scene.Node;
import javafx.scene.input.MouseButton;
import javafx.scene.input.KeyEvent;
import javafx.scene.layout.HBox;
import javafx.scene.layout.Pane;
import javafx.scene.layout.Priority;
import javafx.scene.layout.Region;
import javafx.geometry.Side;
import javafx.scene.layout.VBox;

import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;

import static com.uiptv.util.StringUtils.isBlank;

public class PlainEpisodesListUI extends BaseEpisodesListUI {
    private static final String KEY_CARD_LABELS = "cardLabels";
    private static final String STYLE_CLASS_SELECTED_CARD = "selected-card";
    private static final String STYLE_CLASS_SELECTED_CARD_TEXT = "selected-card-text";
    private final VBox cardsContainer = new VBox(6);
    private final ScrollPane cardsScroll = new ScrollPane(cardsContainer);
    private final PillBar<String> seasonPillBar = new PillBar<>(I18n::formatTabNumberLabel, season -> season);
    private final MenuButton bingeWatchButton = new MenuButton();
    private final Button reloadEpisodesButton = new Button();
    private final Map<EpisodeItem, Pane> renderedCardsByItem = new HashMap<>();
    private final Map<EpisodeItem, PlayingCardIndicator> playingIndicatorsByItem = new HashMap<>();
    private EpisodeItem selectedEpisodeItem;
    private List<EpisodeItem> currentFilteredEpisodes = List.of();
    private static final int EPISODE_VIRTUAL_BUFFER = 3;
    private double estimatedCardHeight = 50;
    private boolean cardsWindowDirty = true;
    private boolean cardWindowUpdateQueued = false;
    private HBox seasonControls;
    private VBox bodyContainer;
    private boolean internalReloadControlVisible = true;
    private List<String> seasonOptions = List.of();

    public PlainEpisodesListUI(EpisodeList channelList, Account account, String categoryTitle, String seriesId, String seriesCategoryId) {
        this(channelList, AccountMediaContext.from(account, Account.AccountAction.series), categoryTitle, seriesId, seriesCategoryId);
    }

    public PlainEpisodesListUI(EpisodeList channelList, AccountMediaContext mediaContext, String categoryTitle, String seriesId, String seriesCategoryId) {
        super(mediaContext, categoryTitle, seriesId, seriesCategoryId);
        finishInit();
        setItems(channelList);
    }

    public PlainEpisodesListUI(Account account, String categoryTitle, String seriesId, String seriesCategoryId) {
        this(AccountMediaContext.from(account, Account.AccountAction.series), categoryTitle, seriesId, seriesCategoryId);
    }

    public PlainEpisodesListUI(AccountMediaContext mediaContext, String categoryTitle, String seriesId, String seriesCategoryId) {
        super(mediaContext, categoryTitle, seriesId, seriesCategoryId);
        finishInit();
    }

    @Override
    protected void initBaseLayout() {
        setPadding(Insets.EMPTY);
        setSpacing(0);
        setMinWidth(0);
        setPrefWidth((double) RootApplication.GUIDED_MAX_WIDTH_PIXELS / 3);
        setMaxWidth(Double.MAX_VALUE);
    }

    @Override
    protected void initWidgets() {
        seasonPillBar.setMaxWidth(Double.MAX_VALUE);
        seasonPillBar.selectedItemProperty().addListener((_, _, _) -> {
            applyEpisodeRows();
            updateBingeWatchButton();
        });

        bingeWatchButton.setFocusTraversable(true);
        bingeWatchButton.getStyleClass().setAll("button");
        bingeWatchButton.getStyleClass().add("binge-watch-menu-button");
        updateBingeWatchButton();
        configureReloadEpisodesButton();

        cardsContainer.setPadding(new Insets(5));
        cardsContainer.setFillWidth(true);
        cardsContainer.setMaxWidth(Double.MAX_VALUE);
        cardsScroll.setFitToWidth(true);
        cardsScroll.setHbarPolicy(ScrollPane.ScrollBarPolicy.NEVER);
        cardsScroll.setVbarPolicy(ScrollPane.ScrollBarPolicy.AS_NEEDED);
        cardsScroll.setMinSize(0, 0);
        cardsScroll.setMaxWidth(Double.MAX_VALUE);
        cardsScroll.setMaxHeight(Double.MAX_VALUE);
        cardsScroll.getStyleClass().add("transparent-scroll-pane");
        cardsContainer.addEventHandler(KeyEvent.KEY_PRESSED, this::handleEpisodeNavigationKeyPressed);
        cardsScroll.vvalueProperty().addListener((_, _, _) -> scheduleCardWindowUpdate());
        cardsScroll.viewportBoundsProperty().addListener((_, _, _) -> scheduleCardWindowUpdate());
        sceneProperty().addListener((_, _, newScene) -> {
            if (newScene != null) {
                scheduleInitialEpisodeFocus();
            }
        });
        visibleProperty().addListener((_, _, visible) -> {
            if (Boolean.TRUE.equals(visible)) {
                scheduleInitialEpisodeFocus();
            }
        });
        contentStack.getChildren().add(buildCardBody());
    }

    private VBox buildCardBody() {
        seasonControls = new HBox(8, seasonPillBar, bingeWatchButton, reloadEpisodesButton);
        seasonControls.setAlignment(Pos.CENTER_LEFT);
        seasonControls.setMaxWidth(Double.MAX_VALUE);
        HBox.setHgrow(seasonPillBar, Priority.ALWAYS);
        bingeWatchButton.setMinWidth(Region.USE_PREF_SIZE);
        bingeWatchButton.setMaxWidth(Region.USE_PREF_SIZE);
        reloadEpisodesButton.setMinWidth(Region.USE_PREF_SIZE);
        reloadEpisodesButton.setMaxWidth(Region.USE_PREF_SIZE);

        bodyContainer = new VBox(6, seasonControls, cardsScroll);
        bodyContainer.setMaxWidth(Double.MAX_VALUE);
        bodyContainer.setMaxHeight(Double.MAX_VALUE);
        HBox.setHgrow(bodyContainer, Priority.ALWAYS);
        VBox.setVgrow(cardsScroll, Priority.ALWAYS);
        return bodyContainer;
    }

    public void applyWatchingNowDetailStyling() {
        if (bodyContainer != null) {
            bodyContainer.setPadding(new Insets(0, 1, 0, 1));
            bodyContainer.setSpacing(1);
        }
    }

    @Override
    protected void onItemsLoaded() {
        refreshSeasonTabs();
        applyEpisodeRows();
        updateBingeWatchButton();
    }

    @Override
    protected void showPlaceholder(String text) {
        cardsContainer.getChildren().setAll(new LoadingStateView(text));
        cardsWindowDirty = true;
    }

    @Override
    protected void setEmptyState(String message, boolean empty) {
        if (seasonControls != null) {
            seasonControls.setManaged(!empty);
            seasonControls.setVisible(!empty);
        }
        updateSeasonPillBarVisibility(!empty);
        cardsScroll.setManaged(!empty);
        cardsScroll.setVisible(!empty);
        emptyStateLabel.setText(message == null ? "" : message);
        emptyStateLabel.setManaged(empty);
        emptyStateLabel.setVisible(empty);
    }

    @Override
    protected void clearEpisodesAndRefreshTabs() {
        itemsLoaded.set(false);
        channelList.getEpisodes().clear();
        allEpisodeItems.clear();
        refreshSeasonTabs();
        applyEpisodeRows();
        updateBingeWatchButton();
    }

    @Override
    protected void onBookmarksRefreshed() {
        applyEpisodeRows();
    }

    @Override
    protected void onWatchedStatesRefreshed() {
        applyEpisodeRows();
    }

    @Override
    protected void navigateToEpisodeTarget(String season, String episodeId, String episodeNumber, String episodeName) {
        String requestedSeason = normalizeNumber(season);
        if (!isBlank(requestedSeason)) {
            selectSeasonTab(requestedSeason);
        }

        EpisodeItem match = findBestEpisodeMatch(season, episodeId, episodeNumber, episodeName);
        if (match == null) {
            return;
        }
        String targetSeason = normalizeNumber(match.getSeason());
        if (!isBlank(targetSeason)) {
            selectSeasonTab(targetSeason);
        }
        applyEpisodeRows();
        Pane card = renderedCardsByItem.get(match);
        if (card != null) {
            setSelectedEpisodeCard(card);
            card.requestFocus();
        }
    }

    private void applyEpisodeRows() {
        if (allEpisodeItems.isEmpty()) {
            renderedCardsByItem.clear();
            playingIndicatorsByItem.clear();
            selectedEpisodeItem = null;
            cardsContainer.getChildren().clear();
            setEmptyState(I18n.tr("autoNoEpisodesFound"), true);
            return;
        }
        setEmptyState("", false);
        String season = selectedSeason();
        List<EpisodeItem> rows;
        if (isBlank(season)) {
            rows = new ArrayList<>(allEpisodeItems);
        } else {
            rows = allEpisodeItems.stream()
                    .filter(item -> season.equals(item.getSeason()))
                    .toList();
        }
        currentFilteredEpisodes = rows;
        if (rows.isEmpty()) {
            cardsContainer.getChildren().add(new Label(I18n.tr("autoNoEpisodesFound")));
            updateBingeWatchButton();
            return;
        }
        updateCardWindow();
        updateBingeWatchButton();
        scheduleInitialEpisodeFocus();
    }

    @Override
    protected List<EpisodeItem> playbackNavigationItems() {
        return List.copyOf(currentFilteredEpisodes);
    }

    @Override
    protected void selectEpisodeForPlayback(EpisodeItem item) {
        if (item == null) {
            return;
        }
        String itemSeason = normalizeNumber(item.getSeason());
        if (!isBlank(itemSeason) && !itemSeason.equals(normalizeNumber(selectedSeason()))) {
            selectSeasonTab(itemSeason);
        }
        if (!currentFilteredEpisodes.contains(item)) {
            return;
        }
        Pane card = renderedCardsByItem.computeIfAbsent(item, this::createEpisodeRow);
        setSelectedEpisodeCard(card);
        if (cardsContainer.getChildren().contains(card)) {
            scrollEpisodeCardIntoView(card);
        }
    }

    private void updateCardWindow() {
        if (currentFilteredEpisodes.isEmpty()) {
            return;
        }
        double viewportHeight = cardsScroll.getViewportBounds().getHeight();
        if (viewportHeight <= 0) {
            renderAllCards(currentFilteredEpisodes);
            return;
        }
        if (cardsWindowDirty || estimatedCardHeight <= 0) {
            measureCardHeight();
            cardsWindowDirty = false;
        }
        double scrollTop = cardsScroll.getVvalue() * Math.max(0, getCardsContentHeight() - viewportHeight);
        int firstIndex = Math.max(0, (int) Math.floor(scrollTop / estimatedCardHeight) - EPISODE_VIRTUAL_BUFFER);
        int visibleCount = Math.max(1, (int) Math.ceil(viewportHeight / estimatedCardHeight) + 2 * EPISODE_VIRTUAL_BUFFER);
        int lastIndex = Math.min(currentFilteredEpisodes.size(), firstIndex + visibleCount);
        renderCardsInRange(currentFilteredEpisodes, firstIndex, lastIndex);
    }

    private void scheduleCardWindowUpdate() {
        if (cardWindowUpdateQueued) {
            return;
        }
        cardWindowUpdateQueued = true;
        Platform.runLater(() -> {
            cardWindowUpdateQueued = false;
            updateCardWindow();
        });
    }

    private void measureCardHeight() {
        if (renderedCardsByItem.isEmpty()) {
            return;
        }
        double maxHeight = 0;
        for (Pane card : renderedCardsByItem.values()) {
            double height = card.getLayoutBounds().getHeight();
            if (height <= 0) {
                height = card.prefHeight(-1);
            }
            maxHeight = Math.max(maxHeight, height);
        }
        if (maxHeight > 0) {
            estimatedCardHeight = Math.ceil(maxHeight);
        }
    }

    private double getCardsContentHeight() {
        int count = currentFilteredEpisodes.size();
        if (count <= 0) {
            return 0;
        }
        return paddingTop(cardsContainer) + (count * estimatedCardHeight) + Math.max(0, count - 1) * cardsContainer.getSpacing();
    }

    private double paddingTop(VBox box) {
        Insets insets = box.getPadding();
        return insets == null ? 0 : insets.getTop();
    }

    private void renderAllCards(List<EpisodeItem> items) {
        cardsContainer.getChildren().clear();
        for (EpisodeItem item : items) {
            Pane card = renderedCardsByItem.computeIfAbsent(item, this::createEpisodeRow);
            cardsContainer.getChildren().add(card);
        }
        applySelectionToVisibleCards();
    }

    private void renderCardsInRange(List<EpisodeItem> items, int firstIndex, int lastIndex) {
        cardsContainer.getChildren().clear();
        for (int index = firstIndex; index < lastIndex; index++) {
            EpisodeItem item = items.get(index);
            Pane card = renderedCardsByItem.computeIfAbsent(item, this::createEpisodeRow);
            cardsContainer.getChildren().add(card);
        }
        applySelectionToVisibleCards();
    }

    private void applySelectionToVisibleCards() {
        if (selectedEpisodeItem == null) {
            return;
        }
        Pane selectedCard = renderedCardsByItem.get(selectedEpisodeItem);
        if (selectedCard != null) {
            applyCardSelection(selectedCard, true);
        }
    }

    private Pane createEpisodeRow(EpisodeItem row) {
        HBox card = new HBox(8);
        card.getStyleClass().addAll("uiptv-card", "plain-text-row-card", "watching-now-episode-card", "watching-now-episode-card-compact");
        card.setAlignment(Pos.CENTER_LEFT);
        card.setFocusTraversable(true);
        card.setMinWidth(0);
        card.setMaxWidth(Double.MAX_VALUE);
        card.setMinHeight(42);

        Label title = new Label(buildEpisodeDisplayTitle(
                row.getSeason(),
                row.getEpisodeNumber(),
                row.getEpisodeName()
        ));
        title.getStyleClass().add("strong-label");
        title.setWrapText(false);
        title.setTextOverrun(OverrunStyle.ELLIPSIS);
        title.setMinWidth(0);
        title.setMaxWidth(Double.MAX_VALUE);
        title.setMouseTransparent(true);
        HBox.setHgrow(title, Priority.ALWAYS);

        // Reactive watching-now badge — shows/hides as watchedProperty changes.
        Label watchedBadge = createWatchingBadge(row);

        // Create menu button for hover context menu (similar to BookmarkChannelListUI and AccountListUI)
        Button menuButton = createEpisodeMenuButton(row);
        
        card.getChildren().add(title);
        card.getProperties().put(KEY_CARD_LABELS, List.of(title));
        addRightClickContextMenu(row, card);
        PlayingCardIndicator playingIndicator = new PlayingCardIndicator();
        playingIndicatorsByItem.put(row, playingIndicator);
        updatePlayingIndicator(row, playingIndicator);
        card.getChildren().add(watchedBadge);
        card.getChildren().add(playingIndicator);
        card.getChildren().add(menuButton);
        configureCardHoverReveal(card);
        card.focusedProperty().addListener((_, _, focused) -> {
            if (Boolean.TRUE.equals(focused)) {
                selectedEpisodeItem = row;
                clearEpisodeCardSelections(card);
                applyCardSelection(card, true);
            }
        });
        card.setOnMouseClicked(event -> {
            if (event.getButton() != MouseButton.PRIMARY) {
                return;
            }
            selectedEpisodeItem = row;
            clearEpisodeCardSelections(card);
            applyCardSelection(card, true);
            card.requestFocus();
            if (event.getClickCount() == 2) {
                play(row, ConfigurationService.getInstance().read().getDefaultPlayerPath());
            }
            event.consume();
        });
        return card;
    }

    private Label createWatchingBadge(EpisodeItem row) {
        Label watched = new Label(I18n.tr("autoWatching"));
        watched.getStyleClass().add("watching-badge");
        watched.setMinWidth(Region.USE_PREF_SIZE);
        watched.setMaxWidth(Region.USE_PREF_SIZE);
        watched.setMouseTransparent(true);
        applyWatchingBadgeVisibility(watched, row.isWatched());
        row.watchedProperty().addListener((_, _, isWatched) -> applyWatchingBadgeVisibility(watched, isWatched));
        return watched;
    }

    private void applyWatchingBadgeVisibility(Label badge, boolean isWatched) {
        badge.setVisible(isWatched);
        badge.setManaged(isWatched);
    }



    @Override
    protected void onPlayingEpisodeChanged() {
        playingIndicatorsByItem.forEach(this::updatePlayingIndicator);
    }

    private void updatePlayingIndicator(EpisodeItem item, PlayingCardIndicator indicator) {
        boolean visible = isPlayingEpisode(item);
        indicator.setManaged(visible);
        indicator.setVisible(visible);
    }

    private Button createEpisodeMenuButton(EpisodeItem item) {
        Button menuButton = new PlayMenuButton(I18n.tr("autoPlay2"));
        menuButton.getStyleClass().add("episode-menu-button");
        menuButton.setOnAction(event -> {
            event.consume();
            // Select the item when menu button is clicked
            selectedEpisodesForMenuButton(item);
            ContextMenu menu = createEpisodeContextMenu(item, menuButton);
            UiI18n.preparePopupControl(menu, menuButton);
            menu.show(menuButton, Side.BOTTOM, 0, 0);
        });
        return menuButton;
    }

    private ContextMenu createEpisodeContextMenu(EpisodeItem item, Button owner) {
        ContextMenu menu = new ContextMenu();
        UiI18n.preparePopupControl(menu, owner);
        populateEpisodeContextMenu(menu, item);
        return menu;
    }

    private List<EpisodeItem> selectedEpisodesForMenuButton(EpisodeItem item) {
        if (item == null) {
            return List.of();
        }
        List<EpisodeItem> selectedItems = List.copyOf(allEpisodeItems);
        boolean itemInSelection = selectedItems.stream().anyMatch(selectedItem -> isSameEpisodeItem(selectedItem, item));
        if (itemInSelection) {
            return selectedItems;
        }
        // Clear current selection and select only this item
        clearEpisodeSelections();
        return List.of(item);
    }

    private boolean isSameEpisodeItem(EpisodeItem left, EpisodeItem right) {
        return left != null && right != null && Objects.equals(left.getEpisodeId(), right.getEpisodeId());
    }

    private void clearEpisodeSelections() {
        // Clear selection logic would go here if needed
        // For now, we'll rely on the context menu selection handling
    }

    private void handleEpisodeNavigationKeyPressed(KeyEvent event) {
        List<Pane> cards = episodeCards();
        if (cards.isEmpty()) {
            return;
        }
        int currentIndex = selectedEpisodeItem == null ? -1 : (int) cards.indexOf(renderedCardsByItem.get(selectedEpisodeItem));
        if (currentIndex < 0) {
            Node focusOwner = getScene() == null ? null : getScene().getFocusOwner();
            for (int index = 0; index < cards.size(); index++) {
                if (isDescendantOf(focusOwner, cards.get(index))) {
                    currentIndex = index;
                    break;
                }
            }
        }
        if (currentIndex < 0) {
            currentIndex = 0;
        }
        int targetIndex = switch (event.getCode()) {
            case UP -> Math.max(0, currentIndex - 1);
            case DOWN -> Math.min(cards.size() - 1, currentIndex + 1);
            case HOME -> 0;
            case END -> cards.size() - 1;
            default -> currentIndex;
        };
        if (targetIndex != currentIndex) {
            focusEpisodeCard(cards.get(targetIndex));
            event.consume();
        }
    }

    private List<Pane> episodeCards() {
        return cardsContainer.getChildren().stream()
                .filter(Pane.class::isInstance)
                .map(Pane.class::cast)
                .filter(Pane::isFocusTraversable)
                .toList();
    }

    private void scheduleInitialEpisodeFocus() {
        Platform.runLater(this::focusSelectedEpisodeIfAppropriate);
    }

    @Override
    protected void requestContentFocus() {
        scheduleInitialEpisodeFocus();
    }

    private void focusSelectedEpisodeIfAppropriate() {
        List<Pane> cards = episodeCards();
        if (cards.isEmpty() || !isDisplayable()) {
            return;
        }
        Pane targetCard = selectedEpisodeItem != null ? renderedCardsByItem.get(selectedEpisodeItem) : null;
        Pane target = targetCard != null && cards.contains(targetCard) ? targetCard : cards.getFirst();
        setSelectedEpisodeCard(target);
        Node focusOwner = getScene().getFocusOwner();
        if (isDescendantOf(focusOwner, cardsContainer) || isProtectedFocusOwner(focusOwner)) {
            return;
        }
        focusEpisodeCard(target);
    }

    private boolean isProtectedFocusOwner(Node focusOwner) {
        return focusOwner instanceof TextInputControl;
    }

    private boolean isDisplayable() {
        if (getScene() == null) {
            return false;
        }
        Node node = this;
        while (node != null) {
            if (!node.isVisible()) {
                return false;
            }
            node = node.getParent();
        }
        return true;
    }

    private void focusEpisodeCard(Pane card) {
        if (card == null) {
            return;
        }
        if (selectedEpisodeItem == null) {
            selectedEpisodeItem = renderedCardsByItem.entrySet().stream()
                    .filter(e -> e.getValue() == card)
                    .map(Map.Entry::getKey)
                    .findFirst()
                    .orElse(null);
        }
        card.requestFocus();
        scrollEpisodeCardIntoView(card);
    }

    private void scrollEpisodeCardIntoView(Pane card) {
        double viewportHeight = cardsScroll.getViewportBounds().getHeight();
        double contentHeight = cardsContainer.getBoundsInLocal().getHeight();
        double scrollableHeight = contentHeight - viewportHeight;
        if (viewportHeight <= 0 || scrollableHeight <= 0) {
            return;
        }
        Bounds bounds = card.getBoundsInParent();
        double viewportTop = cardsScroll.getVvalue() * scrollableHeight;
        double viewportBottom = viewportTop + viewportHeight;
        double targetTop = bounds.getMinY();
        double targetBottom = bounds.getMaxY();
        if (targetTop >= viewportTop && targetBottom <= viewportBottom) {
            return;
        }
        double nextTop = targetTop < viewportTop ? targetTop : targetBottom - viewportHeight;
        cardsScroll.setVvalue(Math.clamp(nextTop / scrollableHeight, 0, 1));
    }

    private void refreshSeasonTabs() {
        String current = selectedSeason();
        List<String> seasons = allEpisodeItems.stream()
                .map(EpisodeItem::getSeason)
                .filter(s -> !isBlank(s))
                .distinct()
                .sorted(Comparator.comparingInt(this::parseNumberOrDefault))
                .toList();
        if (seasons.isEmpty()) {
            seasons = List.of("1");
        }

        seasonOptions = seasons;
        seasonPillBar.setItems(seasonOptions);
        updateSeasonPillBarVisibility(!allEpisodeItems.isEmpty());
        String defaultSeason = seasons.stream()
                .filter("1"::equals)
                .findFirst()
                .orElse(seasons.getFirst());
        if (!isBlank(current)) {
            defaultSeason = seasons.stream()
                    .filter(current::equals)
                    .findFirst()
                    .orElse(defaultSeason);
        }
        seasonPillBar.setSelectedItem(defaultSeason);
    }

    private void updateSeasonPillBarVisibility(boolean hasEpisodes) {
        boolean visible = hasEpisodes && seasonOptions.size() > 1;
        seasonPillBar.setManaged(visible);
        seasonPillBar.setVisible(visible);
    }

    private String selectedSeason() {
        return seasonPillBar.getSelectedItem() == null ? "" : seasonPillBar.getSelectedItem();
    }

    @Override
    protected String selectedBingeWatchSeason() {
        return firstNonBlank(selectedSeason(), "1");
    }

    @Override
    protected void setInternalBingeWatchControlVisible(boolean visible) {
        bingeWatchButton.setManaged(visible);
        bingeWatchButton.setVisible(visible);
    }

    @Override
    protected void setInternalReloadControlVisible(boolean visible) {
        internalReloadControlVisible = visible;
        updateReloadEpisodesButton();
    }

    @Override
    protected void onReloadControlChanged() {
        updateReloadEpisodesButton();
    }

    private void selectSeasonTab(String season) {
        String match = seasonOptions.stream()
                .filter(item -> season.equals(normalizeNumber(item)))
                .findFirst()
                .orElse(null);
        if (match != null) {
            seasonPillBar.setSelectedItem(match);
        }
    }

    private void updateBingeWatchButton() {
        String season = firstNonBlank(selectedSeason(), "1");
        bingeWatchButton.setText(buildBingeWatchMenuLabel(season));
        bingeWatchButton.getItems().clear();
        for (PlaybackUIService.PlayerOption option : PlaybackUIService.getConfiguredPlayerOptions()) {
            MenuItem playerItem = new MenuItem(option.label());
            playerItem.getStyleClass().add("binge-watch-menu-item");
            playerItem.setOnAction(event -> bingeWatchSeason(season, option.playerPath()));
            bingeWatchButton.getItems().add(playerItem);
        }
        bingeWatchButton.setDisable(allEpisodeItems.isEmpty());
        notifyBingeWatchControlChanged();
    }

    private void configureReloadEpisodesButton() {
        reloadEpisodesButton.setFocusTraversable(true);
        reloadEpisodesButton.getStyleClass().setAll("button");
        reloadEpisodesButton.setOnAction(event -> reloadFromServer());
        updateReloadEpisodesButton();
    }

    private void updateReloadEpisodesButton() {
        reloadEpisodesButton.setText(reloadFromServerButtonText());
        reloadEpisodesButton.setDisable(reloadFromServerButtonDisabled());
        reloadEpisodesButton.setManaged(internalReloadControlVisible);
        reloadEpisodesButton.setVisible(internalReloadControlVisible);
    }

    @SuppressWarnings("unchecked")
    private void setSelectedEpisodeCard(Pane current) {
        if (current == null) {
            selectedEpisodeItem = null;
            return;
        }
        clearEpisodeCardSelections(current);
        applyCardSelection(current, true);
        selectedEpisodeItem = renderedCardsByItem.entrySet().stream()
                .filter(e -> e.getValue() == current)
                .map(Map.Entry::getKey)
                .findFirst()
                .orElse(null);
    }

    private void clearEpisodeCardSelections(Pane except) {
        for (Pane card : episodeCards()) {
            if (card != except) {
                applyCardSelection(card, false);
            }
        }
    }

    @SuppressWarnings("unchecked")
    private void applyCardSelection(Pane card, boolean selected) {
        if (card == null) {
            return;
        }
        updateStyle(card.getStyleClass(), STYLE_CLASS_SELECTED_CARD, selected);
        Object labelsObj = card.getProperties().get(KEY_CARD_LABELS);
        if (labelsObj instanceof List<?> labels) {
            for (Object labelObj : labels) {
                if (labelObj instanceof Label label) {
                    updateStyle(label.getStyleClass(), STYLE_CLASS_SELECTED_CARD_TEXT, selected);
                }
            }
        }
    }

    private void updateStyle(javafx.collections.ObservableList<String> styleClass, String style, boolean selected) {
        if (selected) {
            if (!styleClass.contains(style)) {
                styleClass.add(style);
            }
        } else {
            styleClass.remove(style);
        }
    }

    private ContextMenu addRightClickContextMenu(EpisodeItem item, Node owner) {
        if (owner == null) {
            return new ContextMenu();
        }
        final ContextMenu rowMenu = new ContextMenu();
        UiI18n.preparePopupControl(rowMenu, owner);
        rowMenu.setHideOnEscape(true);
        rowMenu.setAutoHide(true);
        owner.setOnContextMenuRequested(event -> {
            if (owner instanceof Pane pane) {
                focusEpisodeCard(pane);
            }
            populateEpisodeContextMenu(rowMenu, item);
            if (!rowMenu.getItems().isEmpty()) {
                rowMenu.show(owner, event.getScreenX(), event.getScreenY());
            }
            event.consume();
        });
        return rowMenu;
    }

    private boolean isDescendantOf(Node node, Node ancestor) {
        Node current = node;
        while (current != null) {
            if (current == ancestor) {
                return true;
            }
            current = current.getParent();
        }
        return false;
    }

    private void populateEpisodeContextMenu(ContextMenu rowMenu, EpisodeItem item) {
        rowMenu.getItems().clear();
        if (item == null) {
            return;
        }
        for (WatchingNowActionMenu.ActionDescriptor action : WatchingNowActionMenu.buildEpisodeStyleActions(
                item.isWatched(),
                PlaybackUIService.getConfiguredPlayerOptions()
        )) {
            switch (action.kind()) {
                case WATCHING_NOW -> {
                    MenuItem watchingNowItem = new MenuItem(I18n.tr("autoWatchingNow"));
                    watchingNowItem.setOnAction(e -> markEpisodeAsWatched(item));
                    rowMenu.getItems().add(watchingNowItem);
                }
                case SEPARATOR -> rowMenu.getItems().add(new SeparatorMenuItem());
                case PLAYER -> {
                    MenuItem playerItem = new MenuItem(action.label());
                    playerItem.setOnAction(e -> {
                        rowMenu.hide();
                        play(item, action.playerPath());
                    });
                    rowMenu.getItems().add(playerItem);
                }
                case REMOVE_WATCHING_NOW -> {
                    MenuItem removeWatchingNowItem = new MenuItem(I18n.tr("autoRemoveWatchingNow"));
                    removeWatchingNowItem.getStyleClass().add("danger-menu-item");
                    removeWatchingNowItem.setOnAction(e -> clearWatchedMarker());
                    rowMenu.getItems().add(removeWatchingNowItem);
                }
            }
        }
    }
}
