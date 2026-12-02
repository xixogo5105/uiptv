package com.uiptv.ui;

import com.uiptv.model.Account;
import com.uiptv.model.AccountMediaContext;
import com.uiptv.service.ConfigurationService;
import com.uiptv.service.ImdbMetadataService;
import com.uiptv.shared.EpisodeList;
import com.uiptv.ui.util.ImageCacheManager;
import com.uiptv.ui.util.UiI18n;
import com.uiptv.util.I18n;
import com.uiptv.util.StringUtils;
import com.uiptv.widget.LoadingStateView;
import com.uiptv.widget.PillBar;
import com.uiptv.widget.PlayingCardIndicator;
import com.uiptv.widget.PlayMenuButton;
import javafx.application.Platform;
import javafx.geometry.Bounds;
import javafx.geometry.Insets;
import javafx.geometry.Pos;
import javafx.geometry.Side;
import javafx.scene.control.Button;
import javafx.scene.control.ButtonBase;
import javafx.scene.control.ContextMenu;
import javafx.scene.control.Label;
import javafx.scene.control.MenuButton;
import javafx.scene.control.MenuItem;
import javafx.scene.control.OverrunStyle;
import javafx.scene.control.ScrollPane;
import javafx.scene.control.SeparatorMenuItem;
import javafx.scene.control.TextInputControl;
import javafx.scene.image.ImageView;
import javafx.scene.input.MouseButton;
import javafx.scene.input.KeyEvent;
import javafx.scene.input.MouseEvent;
import javafx.scene.Node;
import javafx.scene.layout.FlowPane;
import javafx.scene.layout.HBox;
import javafx.scene.layout.Pane;
import javafx.scene.layout.Priority;
import javafx.scene.layout.Region;
import javafx.scene.layout.StackPane;
import javafx.scene.layout.VBox;
import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.Consumer;

import static com.uiptv.util.StringUtils.isBlank;

public class ThumbnailEpisodesListUI extends BaseEpisodesListUI {
    private static final String KEY_CARD_LABELS = "cardLabels";
    private static final String EPISODE_CACHE = "episode";
    private static final String KEY_COVER = "cover";
    private static final String KEY_RATING = "rating";
    private static final String KEY_RELEASE_DATE = "releaseDate";
    private static final String KEY_TITLE = "title";
    private static final String STYLE_CLASS_BUTTON = "button";
    private static final double SERIES_EPISODE_LOADING_INDICATOR_SIZE = 24;
    private static final double SERIES_EPISODE_LOADING_PANEL_HEIGHT = 220;
    private static final int EPISODE_POSTER_FIT_WIDTH = 240;
    private static final int EPISODE_POSTER_FIT_HEIGHT = 135;
    private static final double SINGLE_COLUMN_EPISODE_CARD_WIDTH = 720;
    private static final String I18N_AUTO_LOADING_IMDB_DETAILS = "autoLoadingIMDbDetails";
    private static final String STYLE_CLASS_STRONG_LABEL = "strong-label";
    private static final String STYLE_CLASS_UIPTV_CARD = "uiptv-card";
    private static final String I18N_AUTO_RELEASE_PREFIX = "autoReleasePrefix";
    private static final String STYLE_CLASS_SELECTED_CARD = "selected-card";
    private static final String STYLE_CLASS_SELECTED_CARD_TEXT = "selected-card-text";
    private final PillBar<String> seasonPillBar = new PillBar<>(I18n::formatTabNumberLabel, season -> season);
    private final VBox cardsContainer = new VBox(8);
    private final ScrollPane cardsScroll = new ScrollPane();
    private final StackPane cardsFrame = new StackPane();
    private final VBox header = new VBox(12);
    private final ImageView seriesPosterNode = new ImageView();
    private final StackPane seriesPosterWrap = new StackPane(seriesPosterNode);
    private final VBox headerDetails = new VBox(4);
    private final VBox titleRow = new VBox(4);
    private final Label titleNode = new Label();
    private final Label ratingNode = new Label();
    private final Label genreNode = new Label();
    private final Label releaseNode = new Label();
    private final Label plotNode = new Label();
    private final MenuButton bingeWatchButton = new MenuButton();
    private final Button reloadEpisodesButton = new Button();
    private final LoadingStateView imdbLoadingNode = new LoadingStateView(I18n.tr(I18N_AUTO_LOADING_IMDB_DETAILS), 14);
    private final LoadingStateView episodeLoadingNode = createSeriesEpisodeLoadingNode(I18n.tr(I18N_AUTO_LOADING_IMDB_DETAILS));
    private final FlowPane watchingNowDetailLayout = new FlowPane(14, 14);
    private final VBox watchingNowEpisodesPanel = new VBox(12);
    private final Label episodesTitleNode = new Label(I18n.tr("autoEpisodes"));
    private final Label episodesSeriesTitleNode = new Label();
    private final VBox watchingNowEpisodesTitleText = new VBox(2, episodesTitleNode, episodesSeriesTitleNode);
    private final HBox watchingNowEpisodesTitleRow = new HBox(10);
    private HBox imdbBadgeNode;
    private volatile boolean imdbLoading = false;
    private volatile boolean imdbLoaded = false;
    private final AtomicLong lifecycleGeneration = new AtomicLong();
    private VBox selectedEpisodeCard;
    private EpisodeItem selectedEpisodeItem;
    private List<EpisodeItem> currentFilteredEpisodes = List.of();
    private static final int EPISODE_VIRTUAL_BUFFER = 3;
    private double estimatedCardHeight = 80;
    private boolean cardsWindowDirty = true;
    private boolean cardWindowUpdateQueued = false;
    private boolean watchingNowDetailStylingApplied = false;
    private VBox bodyContainer;
    private final Map<EpisodeItem, VBox> renderedCardsByItem = new HashMap<>();
    private final Map<EpisodeItem, PlayingCardIndicator> playingIndicatorsByItem = new HashMap<>();
    private JSONArray episodeMetadataRows;
    private Consumer<JSONObject> seasonInfoListener;
    private boolean internalBingeWatchControlVisible = true;
    private boolean internalSeriesTitleVisible = true;
    private boolean internalReloadControlVisible = true;
    private List<String> seasonOptions = List.of();
    private String pendingTargetSeason;
    private String pendingTargetEpisodeId;
    private String pendingTargetEpisodeNumber;
    private String pendingTargetEpisodeName;
    private boolean episodeLoadingVisible = false;
    private boolean mediaDrawerDetailMode = false;

    public ThumbnailEpisodesListUI(EpisodeList channelList, Account account, String categoryTitle, String seriesId, String seriesCategoryId) {
        this(channelList, AccountMediaContext.from(account, Account.AccountAction.series), categoryTitle, seriesId, seriesCategoryId);
    }

    public ThumbnailEpisodesListUI(EpisodeList channelList, AccountMediaContext mediaContext, String categoryTitle, String seriesId, String seriesCategoryId) {
        super(mediaContext, categoryTitle, seriesId, seriesCategoryId);
        finishInit();
        setItems(channelList);
    }

    public ThumbnailEpisodesListUI(Account account, String categoryTitle, String seriesId, String seriesCategoryId) {
        this(AccountMediaContext.from(account, Account.AccountAction.series), categoryTitle, seriesId, seriesCategoryId);
    }

    public ThumbnailEpisodesListUI(AccountMediaContext mediaContext, String categoryTitle, String seriesId, String seriesCategoryId) {
        super(mediaContext, categoryTitle, seriesId, seriesCategoryId);
        finishInit();
    }

    @Override
    protected void initWidgets() {
        initHeader();
        seasonPillBar.setMaxWidth(Double.MAX_VALUE);
        seasonPillBar.selectedItemProperty().addListener((_, _, _) -> {
            applySeasonFilter();
            updateBingeWatchButton();
        });

        cardsContainer.setPadding(new Insets(5));
        cardsContainer.setFillWidth(true);
        cardsContainer.setMaxWidth(Double.MAX_VALUE);
        cardsContainer.addEventHandler(KeyEvent.KEY_PRESSED, this::handleEpisodeNavigationKeyPressed);

        cardsScroll.setFitToWidth(true);
        cardsScroll.setHbarPolicy(ScrollPane.ScrollBarPolicy.NEVER);
        cardsScroll.setVbarPolicy(ScrollPane.ScrollBarPolicy.AS_NEEDED);
        cardsScroll.setMinSize(0, 0);
        cardsScroll.setMaxWidth(Double.MAX_VALUE);
        cardsScroll.setMaxHeight(Double.MAX_VALUE);
        cardsScroll.getStyleClass().add("transparent-scroll-pane");

        cardsFrame.getStyleClass().add("episode-loading-frame");
        cardsFrame.setMinSize(0, 0);
        cardsFrame.setMaxSize(Double.MAX_VALUE, Double.MAX_VALUE);
        setEpisodeLoadingOverlayVisible(false, null);
        cardsFrame.getChildren().setAll(cardsContainer);

        bodyContainer = new VBox(6, header, seasonPillBar, cardsFrame);
        bodyContainer.setMinSize(0, 0);
        bodyContainer.setMaxWidth(Double.MAX_VALUE);
        bodyContainer.setPadding(new Insets(0, 4, 0, 4));
        HBox.setHgrow(bodyContainer, Priority.ALWAYS);
        header.setMaxHeight(Double.MAX_VALUE);
        VBox.setVgrow(header, Priority.NEVER);
        VBox.setVgrow(cardsFrame, Priority.ALWAYS);
        VBox.setVgrow(seasonPillBar, Priority.NEVER);
        cardsScroll.setContent(bodyContainer);
        cardsScroll.vvalueProperty().addListener((_, _, _) -> scheduleCardWindowUpdate());
        cardsScroll.viewportBoundsProperty().addListener((_, _, _) -> scheduleCardWindowUpdate());
        contentStack.heightProperty().addListener((_, _, _) -> updateWatchingNowEpisodeScrollHeight());
        watchingNowEpisodesPanel.heightProperty().addListener((_, _, _) -> updateWatchingNowEpisodeScrollHeight());
        sceneProperty().addListener((_, _, newScene) -> {
            if (newScene != null) {
                updateWatchingNowEpisodeScrollHeight();
                scheduleInitialEpisodeFocus();
            }
        });
        visibleProperty().addListener((_, _, visible) -> {
            if (Boolean.TRUE.equals(visible)) {
                scheduleInitialEpisodeFocus();
            }
        });
        contentStack.getChildren().add(cardsScroll);
    }

    @Override
    protected void onItemsLoaded() {
        if (episodeMetadataRows != null) {
            enrichEpisodesFromMeta(allEpisodeItems, episodeMetadataRows);
        }
        applySeriesHeader();
        refreshSeasonTabs();
        applySeasonFilter();
        triggerImdbLazyLoad();
    }

    @Override
    protected void showPlaceholder(String text) {
        setEpisodeLoadingOverlayVisible(false, null);
        cardsContainer.getChildren().setAll(new LoadingStateView(text));
        cardsWindowDirty = true;
    }

    @Override
    protected void setEmptyState(String message, boolean empty) {
        updateHeaderVisibility(!empty);
        updateSeasonPillBarVisibility(!empty);
        cardsFrame.setManaged(!empty);
        cardsFrame.setVisible(!empty);
        emptyStateLabel.setText(message == null ? "" : message);
        emptyStateLabel.setManaged(empty);
        emptyStateLabel.setVisible(empty);
    }

    void setMediaDrawerDetailMode(boolean mediaDrawerDetailMode) {
        if (this.mediaDrawerDetailMode == mediaDrawerDetailMode) {
            return;
        }
        this.mediaDrawerDetailMode = mediaDrawerDetailMode;
        if (watchingNowDetailStylingApplied) {
            syncWatchingNowDetailLayoutChildren();
            applyWatchingNowLayoutSizing(watchingNowDetailLayout.getWidth());
        } else {
            updateHeaderVisibility(!allEpisodeItems.isEmpty());
        }
        if (!allEpisodeItems.isEmpty()) {
            applySeasonFilter();
        }
    }

    @Override
    protected void clearEpisodesAndRefreshTabs() {
        itemsLoaded.set(false);
        channelList.getEpisodes().clear();
        allEpisodeItems.clear();
        renderedCardsByItem.clear();
        playingIndicatorsByItem.clear();
        refreshSeasonTabs();
        applySeasonFilter();
    }

    @Override
    protected void onBookmarksRefreshed() {
        applySeasonFilter();
    }

    @Override
    protected void onWatchedStatesRefreshed() {
        applySeasonFilter();
    }

    @Override
    protected void navigateToEpisodeTarget(String season, String episodeId, String episodeNumber, String episodeName) {
        this.pendingTargetSeason = season;
        this.pendingTargetEpisodeId = episodeId;
        this.pendingTargetEpisodeNumber = episodeNumber;
        this.pendingTargetEpisodeName = episodeName;
        String requestedSeason = normalizeNumber(season);
        if (!isBlank(requestedSeason)) {
            selectSeasonPill(requestedSeason);
        }

        EpisodeItem match = findBestEpisodeMatch(season, episodeId, episodeNumber, episodeName);
        if (match == null) {
            return;
        }

        String targetSeason = normalizeNumber(match.getSeason());
        if (!isBlank(targetSeason)) {
            selectSeasonPill(targetSeason);
        }

        applySeasonFilter();
        VBox card = renderedCardsByItem.get(match);
        if (card == null) {
            int matchIndex = currentFilteredEpisodes.indexOf(match);
            if (matchIndex >= 0) {
                renderCardsInRange(currentFilteredEpisodes, matchIndex, matchIndex + 1);
                card = renderedCardsByItem.get(match);
                cardsScroll.setVvalue((double) matchIndex / Math.max(1, currentFilteredEpisodes.size() - 1));
            }
            if (card == null) {
                return;
            }
        }
        focusEpisodeCard(card);
    }

    private void setEpisodeLoadingOverlayVisible(boolean visible, String message) {
        episodeLoadingVisible = visible;
        if (message != null) {
            episodeLoadingNode.setMessage(message);
        }
        syncEpisodeLoadingNode();
    }

    private void syncEpisodeLoadingNode() {
        episodeLoadingNode.setVisible(episodeLoadingVisible);
        episodeLoadingNode.setManaged(episodeLoadingVisible);
        if (episodeLoadingVisible && !renderedCardsByItem.isEmpty()) {
            scheduleCardWindowUpdate();
        }
    }

    private static LoadingStateView createSeriesEpisodeLoadingNode(String message) {
        LoadingStateView loadingNode = new LoadingStateView(message, SERIES_EPISODE_LOADING_INDICATOR_SIZE);
        loadingNode.getStyleClass().add("series-inline-loading-state");
        loadingNode.setAlignment(Pos.CENTER);
        loadingNode.setMinHeight(SERIES_EPISODE_LOADING_PANEL_HEIGHT);
        loadingNode.setPrefHeight(SERIES_EPISODE_LOADING_PANEL_HEIGHT);
        loadingNode.setMaxSize(Double.MAX_VALUE, Double.MAX_VALUE);
        return loadingNode;
    }

    private void initHeader() {
        header.setAlignment(Pos.TOP_LEFT);
        header.setFillWidth(true);
        header.getStyleClass().add("uiptv-outline-pane");
        header.setPadding(new Insets(5));

        seriesPosterNode.setFitWidth(170);
        seriesPosterNode.setFitHeight(250);
        seriesPosterNode.setPreserveRatio(true);
        seriesPosterNode.setSmooth(true);
        seriesPosterWrap.setAlignment(Pos.CENTER);
        seriesPosterWrap.setMaxWidth(Double.MAX_VALUE);

        titleNode.getStyleClass().add(STYLE_CLASS_STRONG_LABEL);
        titleNode.setWrapText(true);
        titleNode.setTextOverrun(OverrunStyle.CLIP);
        titleNode.setMaxWidth(Double.MAX_VALUE);
        titleNode.setMinWidth(0);
        titleNode.setMinHeight(Region.USE_PREF_SIZE);
        HBox.setHgrow(titleNode, Priority.ALWAYS);
        plotNode.setWrapText(true);
        plotNode.setMaxWidth(Double.MAX_VALUE);
        plotNode.setMinWidth(0);
        plotNode.setMinHeight(Region.USE_PREF_SIZE);
        titleRow.setAlignment(Pos.TOP_LEFT);
        titleRow.setMaxWidth(Double.MAX_VALUE);
        headerDetails.setMaxWidth(Double.MAX_VALUE);
        headerDetails.setFillWidth(true);
        headerDetails.setMaxHeight(Double.MAX_VALUE);
        VBox.setVgrow(plotNode, Priority.ALWAYS);
        plotNode.prefWidthProperty().bind(headerDetails.widthProperty().subtract(6));
        titleNode.prefWidthProperty().bind(headerDetails.widthProperty().subtract(6));
        bingeWatchButton.setFocusTraversable(true);
        bingeWatchButton.getStyleClass().setAll(STYLE_CLASS_BUTTON);
        bingeWatchButton.getStyleClass().add("binge-watch-menu-button");
        bingeWatchButton.setOnShowing(event -> {
            ContextMenu menu = bingeWatchButton.getContextMenu();
            if (menu != null && !menu.getStyleClass().contains("binge-watch-context-menu")) {
                menu.getStyleClass().add("binge-watch-context-menu");
            }
        });
        configureReloadEpisodesButton();
        titleRow.getChildren().setAll(titleNode, bingeWatchButton, reloadEpisodesButton);
        refreshTitleRowVisibility();
        headerDetails.getChildren().setAll(titleRow);
        HBox.setHgrow(headerDetails, Priority.ALWAYS);

        header.getChildren().setAll(seriesPosterWrap, headerDetails);
    }

    @Override
    protected void setInternalBingeWatchControlVisible(boolean visible) {
        internalBingeWatchControlVisible = visible;
        refreshTitleRowVisibility();
    }

    @Override
    protected void setInternalSeriesTitleVisible(boolean visible) {
        internalSeriesTitleVisible = visible;
        refreshTitleRowVisibility();
    }

    @Override
    protected void setInternalReloadControlVisible(boolean visible) {
        internalReloadControlVisible = visible;
        updateReloadEpisodesButton();
        refreshTitleRowVisibility();
    }

    @Override
    protected void onReloadControlChanged() {
        updateReloadEpisodesButton();
        setEpisodeLoadingOverlayVisible(
                isReloadFromServerInProgress() && !allEpisodeItems.isEmpty(),
                I18n.tr("autoLoadingEpisodesFor", categoryTitle)
        );
    }

    @Override
    protected void beforeApplyingPortalReload(EpisodeList refreshed) {
        lifecycleGeneration.incrementAndGet();
        imdbLoaded = false;
        imdbLoading = false;
        imdbBadgeNode = null;
    }

    private void refreshTitleRowVisibility() {
        titleNode.setManaged(internalSeriesTitleVisible);
        titleNode.setVisible(internalSeriesTitleVisible);
        bingeWatchButton.setManaged(internalBingeWatchControlVisible);
        bingeWatchButton.setVisible(internalBingeWatchControlVisible);
        reloadEpisodesButton.setManaged(internalReloadControlVisible);
        reloadEpisodesButton.setVisible(internalReloadControlVisible);
        boolean titleRowVisible = watchingNowDetailStylingApplied
                ? internalSeriesTitleVisible
                : internalSeriesTitleVisible || internalBingeWatchControlVisible || internalReloadControlVisible;
        titleRow.setManaged(titleRowVisible);
        titleRow.setVisible(titleRowVisible);
        watchingNowEpisodesTitleRow.setManaged(watchingNowDetailStylingApplied);
        watchingNowEpisodesTitleRow.setVisible(watchingNowDetailStylingApplied);
    }

    public void applyWatchingNowDetailStyling() {
        if (watchingNowDetailStylingApplied) {
            return;
        }
        watchingNowDetailStylingApplied = true;
        header.getStyleClass().remove("uiptv-outline-pane");
        header.getStyleClass().remove(STYLE_CLASS_UIPTV_CARD);
        header.getStyleClass().add("watching-now-series-info-panel");
        seriesPosterWrap.getStyleClass().add("watching-now-series-poster-wrap");
        bingeWatchButton.getStyleClass().remove("binge-watch-menu-button");
        if (!bingeWatchButton.getStyleClass().contains("watching-now-binge-button")) {
            bingeWatchButton.getStyleClass().add("watching-now-binge-button");
        }
        titleNode.getStyleClass().add("watching-now-series-detail-title");
        for (Label label : List.of(ratingNode, genreNode, releaseNode, plotNode)) {
            label.getStyleClass().add("watching-now-series-meta-line");
        }
        configureWatchingNowEpisodesPanel();
        if (bodyContainer != null) {
            bodyContainer.setSpacing(0);
            bodyContainer.setPadding(Insets.EMPTY);
            bodyContainer.getChildren().setAll(watchingNowDetailLayout);
            VBox.setVgrow(watchingNowDetailLayout, Priority.ALWAYS);
        }
        updateWatchingNowEpisodeScrollHeight();
        header.setMinWidth(0);
        header.setPrefWidth(330);
        header.setMaxWidth(380);
        seriesPosterNode.setFitWidth(260);
        seriesPosterNode.setFitHeight(390);
        cardsContainer.setPadding(new Insets(2, 0, 8, 0));
        applyWatchingNowLayoutSizing(watchingNowDetailLayout.getWidth());
        watchingNowDetailLayout.widthProperty().addListener((_, _, width) ->
                applyWatchingNowLayoutSizing(width.doubleValue()));
    }

    private void updateWatchingNowEpisodeScrollHeight() {
        // Height constraints are no longer needed because cardsScroll now wraps
        // the entire column content and handles scrolling naturally.
    }

    private void configureWatchingNowEpisodesPanel() {
        watchingNowDetailLayout.getStyleClass().add("watching-now-series-detail-layout");
        watchingNowDetailLayout.setAlignment(Pos.TOP_LEFT);
        watchingNowDetailLayout.setMinWidth(0);
        watchingNowDetailLayout.setMaxWidth(Double.MAX_VALUE);
        watchingNowDetailLayout.setMinHeight(0);
        watchingNowDetailLayout.setMaxHeight(Double.MAX_VALUE);

        watchingNowEpisodesPanel.getStyleClass().add("watching-now-episodes-panel");
        watchingNowEpisodesPanel.setMinWidth(0);
        watchingNowEpisodesPanel.setMaxWidth(Double.MAX_VALUE);
        watchingNowEpisodesPanel.setMinHeight(0);
        watchingNowEpisodesPanel.setMaxHeight(Double.MAX_VALUE);

        episodesTitleNode.getStyleClass().add("watching-now-episodes-title");
        episodesSeriesTitleNode.getStyleClass().add("watching-now-episodes-series-title");
        episodesSeriesTitleNode.setWrapText(true);
        episodesSeriesTitleNode.setMinWidth(0);
        episodesSeriesTitleNode.setMaxWidth(Double.MAX_VALUE);

        watchingNowEpisodesTitleText.setMinWidth(0);
        watchingNowEpisodesTitleText.setMaxWidth(Double.MAX_VALUE);
        HBox.setHgrow(watchingNowEpisodesTitleText, Priority.ALWAYS);

        watchingNowEpisodesTitleRow.setAlignment(Pos.CENTER_LEFT);
        watchingNowEpisodesTitleRow.setMinWidth(0);
        watchingNowEpisodesTitleRow.setMaxWidth(Double.MAX_VALUE);
        detachFromParent(bingeWatchButton);
        watchingNowEpisodesTitleRow.getChildren().setAll(watchingNowEpisodesTitleText, bingeWatchButton);

        cardsContainer.getStyleClass().add("watching-now-episode-card-list");
        detachFromParent(header);
        detachFromParent(seasonPillBar);
        detachFromParent(cardsFrame);
        watchingNowEpisodesPanel.getChildren().setAll(watchingNowEpisodesTitleRow, seasonPillBar, cardsFrame);
        VBox.setVgrow(cardsFrame, Priority.ALWAYS);
        syncWatchingNowDetailLayoutChildren();
        refreshTitleRowVisibility();
        updateHeaderVisibility(!allEpisodeItems.isEmpty());
    }

    private void syncWatchingNowDetailLayoutChildren() {
        if (!watchingNowDetailStylingApplied) {
            return;
        }
        if (mediaDrawerDetailMode) {
            if (watchingNowDetailLayout.getChildren().size() != 1
                    || watchingNowDetailLayout.getChildren().getFirst() != watchingNowEpisodesPanel) {
                detachFromParent(watchingNowEpisodesPanel);
                watchingNowDetailLayout.getChildren().setAll(watchingNowEpisodesPanel);
            }
            updateHeaderVisibility(false);
            return;
        }
        if (watchingNowDetailLayout.getChildren().size() != 2
                || watchingNowDetailLayout.getChildren().getFirst() != header
                || watchingNowDetailLayout.getChildren().get(1) != watchingNowEpisodesPanel) {
            detachFromParent(header);
            detachFromParent(watchingNowEpisodesPanel);
            watchingNowDetailLayout.getChildren().setAll(header, watchingNowEpisodesPanel);
        }
        updateHeaderVisibility(!allEpisodeItems.isEmpty());
    }

    private void detachFromParent(Node node) {
        if (node != null && node.getParent() instanceof Pane pane) {
            pane.getChildren().remove(node);
        }
    }

    private void applyWatchingNowLayoutSizing(double availableWidth) {
        double width = Math.max(240, availableWidth <= 0 ? 720 : availableWidth);
        if (mediaDrawerDetailMode) {
            watchingNowEpisodesPanel.setPrefWidth(Math.max(240, width - 4));
            watchingNowEpisodesPanel.setMaxWidth(Double.MAX_VALUE);
            return;
        }
        boolean stacked = width < 840;
        if (stacked) {
            double panelWidth = Math.max(220, width - 4);
            header.setPrefWidth(panelWidth);
            header.setMaxWidth(Double.MAX_VALUE);
            watchingNowEpisodesPanel.setPrefWidth(panelWidth);
            return;
        }
        double detailsWidth = Math.clamp(width * 0.32, 280, 340);
        header.setPrefWidth(detailsWidth);
        header.setMaxWidth(380);
        watchingNowEpisodesPanel.setPrefWidth(Math.max(420, width - detailsWidth - 18));
    }

    private void applySeriesHeader() {
        String title = firstNonBlank(seasonInfo.optString("name", ""), categoryTitle);
        titleNode.setText(title);
        episodesSeriesTitleNode.setText(title);

        headerDetails.getChildren().removeAll(ratingNode, genreNode, releaseNode, plotNode, imdbLoadingNode);
        if (imdbBadgeNode != null) {
            headerDetails.getChildren().remove(imdbBadgeNode);
        }
        if (watchingNowDetailStylingApplied) {
            titleRow.getChildren().setAll(titleNode);
            detachFromParent(bingeWatchButton);
            watchingNowEpisodesTitleRow.getChildren().setAll(watchingNowEpisodesTitleText, bingeWatchButton);
        } else {
            titleRow.getChildren().setAll(titleNode, bingeWatchButton, reloadEpisodesButton);
        }
        refreshTitleRowVisibility();
        if (!headerDetails.getChildren().contains(titleRow)) {
            headerDetails.getChildren().add(0, titleRow);
        }

        populateHeaderDetails();
        updateBingeWatchButton();

        String cover = sanitizePosterUrl(normalizeImageUrl(seasonInfo.optString(KEY_COVER, "")));
        if (isBlank(cover)) {
            cover = allEpisodeItems.stream().map(EpisodeItem::getLogo).map(this::sanitizePosterUrl).filter(s -> !isBlank(s)).findFirst().orElse("");
        }
        if (!isBlank(cover)) {
            seasonInfo.put(KEY_COVER, cover);
            String finalCover = cover;
            ImageCacheManager.loadImageAsync(cover, EPISODE_CACHE, null,
                    ImageCacheManager.ImageProfile.MEDIA_ARTWORK)
                    .thenAccept(image -> {
                        if (image != null) {
                            Platform.runLater(() -> seriesPosterNode.setImage(image));
                        } else {
                            com.uiptv.util.AppLog.addWarningLog(ThumbnailEpisodesListUI.class, "EpisodesListUI series poster failed: " + finalCover);
                        }
                    });
        }
        publishSeasonInfo();
    }

    private void populateHeaderDetails() {
        String rating = StringUtils.formatRating(seasonInfo.optString(KEY_RATING, ""));
        if (!isBlank(rating)) {
            ratingNode.setText(I18n.tr("autoImdbPrefix", rating));
        }

        String imdbUrl = seasonInfo.optString("imdbUrl", "");
        imdbBadgeNode = SeriesCardUiSupport.createImdbRatingPill(rating, imdbUrl);
        if (imdbBadgeNode != null) {
            headerDetails.getChildren().add(imdbBadgeNode);
        }
        if (imdbLoading && !imdbLoaded) {
            headerDetails.getChildren().add(imdbLoadingNode);
        }

        String genre = seasonInfo.optString("genre", "");
        if (!isBlank(genre)) {
            genreNode.setText(I18n.tr("autoGenrePrefix", genre));
            headerDetails.getChildren().add(genreNode);
        }

        String releaseDate = seasonInfo.optString(KEY_RELEASE_DATE, "");
        if (!isBlank(releaseDate)) {
            releaseNode.setText(I18n.tr(I18N_AUTO_RELEASE_PREFIX, shortDateOnly(releaseDate)));
            headerDetails.getChildren().add(releaseNode);
        }

        String plot = seasonInfo.optString("plot", "");
        if (!isBlank(plot)) {
            plotNode.setText(plot);
            headerDetails.getChildren().add(plotNode);
        }
    }

    private void publishSeasonInfo() {
        if (seasonInfoListener != null) {
            seasonInfoListener.accept(new JSONObject(seasonInfo.toString()));
        }
    }

    private String sanitizePosterUrl(String url) {
        if (isBlank(url)) {
            return "";
        }
        if (url.startsWith("data:image/")) {
            int commaIndex = url.indexOf(',');
            int payloadLength = commaIndex >= 0 && commaIndex < url.length() - 1 ? url.length() - commaIndex - 1 : 0;
            if (payloadLength < 512) {
                return "";
            }
        }
        return url;
    }

    public void setSeasonInfoListener(Consumer<JSONObject> seasonInfoListener) {
        this.seasonInfoListener = seasonInfoListener;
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

    private void updateHeaderVisibility(boolean hasEpisodes) {
        boolean visible = hasEpisodes && !mediaDrawerDetailMode;
        header.setManaged(visible);
        header.setVisible(visible);
    }

    private void applySeasonFilter() {
        if (allEpisodeItems.isEmpty()) {
            selectedEpisodeCard = null;
            selectedEpisodeItem = null;
            renderedCardsByItem.clear();
            playingIndicatorsByItem.clear();
            cardsContainer.getChildren().clear();
            setEmptyState(I18n.tr("autoNoEpisodesFound"), true);
            updateBingeWatchButton();
            return;
        }
        setEmptyState("", false);
        selectedEpisodeCard = null;
        selectedEpisodeItem = null;
        cardsContainer.getChildren().clear();
        String season = selectedSeason();
        List<EpisodeItem> filtered;
        if (isBlank(season)) {
            filtered = new ArrayList<>(allEpisodeItems);
        } else {
            filtered = allEpisodeItems.stream().filter(i -> season.equals(i.getSeason())).toList();
        }
        currentFilteredEpisodes = filtered;
        if (filtered.isEmpty()) {
            cardsContainer.getChildren().add(new Label(I18n.tr("autoNoEpisodesFound")));
            syncEpisodeLoadingNode();
            updateBingeWatchButton();
            return;
        }
        updateCardWindow();
        syncEpisodeLoadingNode();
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
            selectSeasonPill(itemSeason);
        }
        if (!currentFilteredEpisodes.contains(item)) {
            return;
        }
        VBox card = renderedCardsByItem.computeIfAbsent(item, candidate ->
                mediaDrawerDetailMode ? createDrawerEpisodeRow(candidate) : createEpisodeCard(candidate));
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
        for (VBox card : renderedCardsByItem.values()) {
            double height = card.getLayoutBounds().getHeight();
            if (height <= 0) {
                height = card.getHeight();
            }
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
        double cardHeight = estimatedCardHeight;
        int count = currentFilteredEpisodes.size();
        if (count <= 0) {
            return 0;
        }
        return paddingTop(cardsContainer) + (count * cardHeight) + Math.max(0, count - 1) * cardsContainer.getSpacing();
    }

    private double paddingTop(VBox box) {
        Insets insets = box.getPadding();
        return insets == null ? 0 : insets.getTop();
    }

    private void renderAllCards(List<EpisodeItem> items) {
        cardsContainer.getChildren().clear();
        for (EpisodeItem item : items) {
            VBox card = renderedCardsByItem.computeIfAbsent(item, k ->
                    mediaDrawerDetailMode ? createDrawerEpisodeRow(k) : createEpisodeCard(k));
            cardsContainer.getChildren().add(card);
        }
        if (episodeLoadingVisible) {
            cardsContainer.getChildren().add(0, episodeLoadingNode);
        }
        applySelectionToVisibleCards();
    }

    private void renderCardsInRange(List<EpisodeItem> items, int firstIndex, int lastIndex) {
        cardsContainer.getChildren().clear();
        for (int index = firstIndex; index < lastIndex; index++) {
            EpisodeItem item = items.get(index);
            VBox card = renderedCardsByItem.computeIfAbsent(item, k ->
                    mediaDrawerDetailMode ? createDrawerEpisodeRow(k) : createEpisodeCard(k));
            cardsContainer.getChildren().add(card);
        }
        if (episodeLoadingVisible && !cardsContainer.getChildren().contains(episodeLoadingNode)) {
            cardsContainer.getChildren().add(0, episodeLoadingNode);
        }
        applySelectionToVisibleCards();
    }

    private void applySelectionToVisibleCards() {
        if (selectedEpisodeItem == null) {
            return;
        }
        VBox selectedCard = renderedCardsByItem.get(selectedEpisodeItem);
        if (selectedCard != null) {
            selectedEpisodeCard = selectedCard;
            applyCardSelection(selectedCard, true);
        }
    }

    private String selectedSeason() {
        return seasonPillBar.getSelectedItem() == null ? "" : seasonPillBar.getSelectedItem();
    }

    private void selectSeasonPill(String season) {
        if (isBlank(season)) {
            return;
        }
        String normalized = normalizeNumber(season);
        String match = seasonOptions.stream()
                .filter(item -> normalized.equals(normalizeNumber(item)))
                .findFirst()
                .orElse(null);
        if (match != null) {
            seasonPillBar.setSelectedItem(match);
        }
    }

    @Override
    protected String selectedBingeWatchSeason() {
        return firstNonBlank(selectedSeason(), "1");
    }

    private VBox createEpisodeCard(EpisodeItem row) {
        VBox root = new VBox(8);
        root.setPadding(new Insets(10));
        root.getStyleClass().add(STYLE_CLASS_UIPTV_CARD);
        if (watchingNowDetailStylingApplied) {
            root.getStyleClass().add("watching-now-episode-card");
        }
        root.setFocusTraversable(true);
        root.setMinWidth(0);
        root.setMaxWidth(Double.MAX_VALUE);

        HBox top = new HBox(10);
        top.setAlignment(Pos.TOP_LEFT);

        ImageView poster = createEpisodePoster(row);
        StackPane posterWrap = new StackPane(poster);
        posterWrap.setAlignment(Pos.CENTER_LEFT);
        posterWrap.setMinWidth(EPISODE_POSTER_FIT_WIDTH);
        posterWrap.setPrefWidth(EPISODE_POSTER_FIT_WIDTH);
        posterWrap.setMaxWidth(EPISODE_POSTER_FIT_WIDTH);

        VBox text = new VBox(4);
        text.setMinWidth(0);
        text.setMaxWidth(Double.MAX_VALUE);
        text.setFillWidth(true);
        HBox.setHgrow(text, Priority.ALWAYS);

        HBox badges = new HBox(4);
        badges.setAlignment(Pos.CENTER_RIGHT);
        Label watchingBadge = createWatchingBadge(row, false);
        PlayingCardIndicator playingIndicator = new PlayingCardIndicator();
        playingIndicatorsByItem.put(row, playingIndicator);
        updatePlayingIndicator(row, playingIndicator);
        badges.getChildren().add(playingIndicator);
        ContextMenu rowMenu = addRightClickContextMenu(row, root);
        Button playButton = new PlayMenuButton(I18n.tr("autoPlay2"));
        playButton.getStyleClass().add("episode-play-button");
        playButton.setOnAction(event -> {
            event.consume();
            rowMenu.hide();
            populateEpisodeContextMenu(rowMenu, row);
            rowMenu.show(playButton, Side.BOTTOM, 0, 0);
        });
        badges.getChildren().add(playButton);
        badges.getChildren().add(watchingBadge);

        Label title = new Label(buildEpisodeDisplayTitle(row.getSeason(), row.getEpisodeNumber(), row.getEpisodeName()));
        title.setWrapText(true);
        title.setMaxWidth(Double.MAX_VALUE);
        title.setMinWidth(0);
        title.setMinHeight(Region.USE_PREF_SIZE);
        title.getStyleClass().add(STYLE_CLASS_STRONG_LABEL);
        HBox episodeTitleRow = new HBox(8, title, badges);
        episodeTitleRow.setAlignment(Pos.TOP_LEFT);
        episodeTitleRow.setMinWidth(0);
        episodeTitleRow.setMaxWidth(Double.MAX_VALUE);
        HBox.setHgrow(title, Priority.ALWAYS);
        text.getChildren().add(episodeTitleRow);
        List<Label> cardLabels = new ArrayList<>();
        cardLabels.add(title);
        addEpisodeMetaLabels(text, row, cardLabels);
        addEpisodePlotLabel(text, row, cardLabels);
        top.getChildren().addAll(posterWrap, text);
        root.getChildren().add(top);
        configureResponsiveEpisodeCardLayout(root, top, posterWrap, poster, text);
        root.getProperties().put(KEY_CARD_LABELS, cardLabels);
        root.focusedProperty().addListener((_, _, focused) -> {
            if (Boolean.TRUE.equals(focused)) {
                setSelectedEpisodeCard(root);
            }
        });
        configureCardHoverReveal(root);

        root.setOnMouseClicked(event -> {
            if (event.getButton() != MouseButton.PRIMARY) {
                return;
            }
            if (isInteractiveChildEvent(root, event)) {
                return;
            }
            setSelectedEpisodeCard(root);
            root.requestFocus();
            if (event.getClickCount() == 2) {
                play(row, ConfigurationService.getInstance().read().getDefaultPlayerPath());
            }
            event.consume();
        });
        return root;
    }

    private void configureResponsiveEpisodeCardLayout(
            VBox root, HBox horizontalRow, StackPane posterWrap, ImageView poster, VBox text) {
        Runnable updateLayout = () -> {
            double availableWidth = Math.max(0, root.getWidth() - root.getInsets().getLeft() - root.getInsets().getRight());
            boolean singleColumn = availableWidth <= SINGLE_COLUMN_EPISODE_CARD_WIDTH;
            boolean currentlySingleColumn = root.getChildren().size() == 2
                    && root.getChildren().get(0) == posterWrap;

            if (singleColumn && !currentlySingleColumn) {
                horizontalRow.getChildren().clear();
                root.getChildren().setAll(posterWrap, text);
            } else if (!singleColumn && currentlySingleColumn) {
                root.getChildren().clear();
                horizontalRow.getChildren().setAll(posterWrap, text);
                root.getChildren().setAll(horizontalRow);
            }

            if (singleColumn) {
                posterWrap.setMinWidth(0);
                posterWrap.setPrefWidth(availableWidth);
                posterWrap.setMaxWidth(Double.MAX_VALUE);
                poster.setFitWidth(availableWidth);
                poster.setFitHeight(0);
            } else {
                posterWrap.setMinWidth(EPISODE_POSTER_FIT_WIDTH);
                posterWrap.setPrefWidth(EPISODE_POSTER_FIT_WIDTH);
                posterWrap.setMaxWidth(EPISODE_POSTER_FIT_WIDTH);
                poster.setFitWidth(EPISODE_POSTER_FIT_WIDTH);
                poster.setFitHeight(EPISODE_POSTER_FIT_HEIGHT);
            }
        };
        root.widthProperty().addListener((_, _, _) -> {
            double previousFitWidth = poster.getFitWidth();
            updateLayout.run();
            if (Math.abs(previousFitWidth - poster.getFitWidth()) > 0.5) {
                cardsWindowDirty = true;
                scheduleCardWindowUpdate();
            }
        });
        updateLayout.run();
    }

    private Label createWatchingBadge(EpisodeItem row, boolean fillWidth) {
        Label watched = new Label(I18n.tr("autoWatching"));
        watched.getStyleClass().add("watching-badge");
        watched.setMinWidth(Region.USE_PREF_SIZE);
        watched.setMaxWidth(fillWidth ? Double.MAX_VALUE : Region.USE_PREF_SIZE);
        watched.setMouseTransparent(true);
        updateWatchingBadge(watched, row.isWatched());
        row.watchedProperty().addListener((_, _, isWatched) -> updateWatchingBadge(watched, isWatched));
        return watched;
    }

    private void updateWatchingBadge(Label watched, boolean isWatched) {
        watched.setVisible(isWatched);
        watched.setManaged(isWatched);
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

    private void addEpisodeMetaLabels(VBox text, EpisodeItem row, List<Label> cardLabels) {
        if (!isBlank(row.getReleaseDate())) {
            Label release = new Label(I18n.tr(I18N_AUTO_RELEASE_PREFIX, shortDateOnly(row.getReleaseDate())));
            if (watchingNowDetailStylingApplied) {
                release.getStyleClass().add("watching-now-episode-meta-label");
            }
            text.getChildren().add(release);
            cardLabels.add(release);
        }
        if (!isBlank(StringUtils.formatRating(row.getRating()))) {
            Label rating = new Label(I18n.tr("autoRatingPrefix", StringUtils.formatRating(row.getRating())));
            if (watchingNowDetailStylingApplied) {
                rating.getStyleClass().add("watching-now-episode-meta-label");
            }
            text.getChildren().add(rating);
            cardLabels.add(rating);
        }
    }

    private void addEpisodePlotLabel(VBox root, EpisodeItem row, List<Label> cardLabels) {
        if (!isBlank(row.getPlot())) {
            Label plot = new Label(row.getPlot());
            plot.setWrapText(true);
            plot.setMaxWidth(Double.MAX_VALUE);
            plot.setMinWidth(0);
            plot.setMinHeight(Region.USE_PREF_SIZE);
            if (watchingNowDetailStylingApplied) {
                plot.getStyleClass().add("watching-now-episode-plot");
            }
            root.getChildren().add(plot);
            cardLabels.add(plot);
        }
    }

    private boolean isInteractiveChildEvent(Pane card, MouseEvent event) {
        Object target = event.getTarget();
        while (target instanceof Node node && node != card) {
            if (node instanceof ButtonBase) {
                return true;
            }
            target = node.getParent();
        }
        return false;
    }

    private VBox createDrawerEpisodeRow(EpisodeItem row) {
        VBox root = new VBox(2);
        root.setPadding(new Insets(8, 9, 8, 9));
        root.getStyleClass().addAll(STYLE_CLASS_UIPTV_CARD, "watching-now-episode-card", "watching-now-episode-card-compact", "watching-now-episode-drawer-row");
        root.setFocusTraversable(true);
        root.setMinWidth(0);
        root.setMaxWidth(Double.MAX_VALUE);
        root.setMinHeight(44);
        root.setPrefHeight(Region.USE_COMPUTED_SIZE);

        Label title = new Label(buildEpisodeDisplayTitle(row.getSeason(), row.getEpisodeNumber(), row.getEpisodeName()));
        title.getStyleClass().addAll(STYLE_CLASS_STRONG_LABEL, "watching-now-episode-drawer-title");
        title.setWrapText(true);
        title.setMinWidth(0);
        title.setMaxWidth(Double.MAX_VALUE);
        title.setMouseTransparent(true);
        HBox.setHgrow(title, Priority.ALWAYS);

        HBox titleBox = new HBox(6, title);
        titleBox.setAlignment(Pos.CENTER_LEFT);
        titleBox.setMinWidth(0);
        titleBox.setMaxWidth(Double.MAX_VALUE);

        Label meta = new Label(drawerEpisodeMeta(row));
        meta.getStyleClass().add("watching-now-episode-drawer-meta");
        meta.setWrapText(true);
        meta.setMinWidth(0);
        meta.setMaxWidth(Double.MAX_VALUE);
        meta.setMouseTransparent(true);
        meta.setVisible(!isBlank(meta.getText()));
        meta.setManaged(!isBlank(meta.getText()));

        // Create menu button for hover context menu (similar to BookmarkChannelListUI and AccountListUI)
        Button menuButton = createEpisodeMenuButton(row);
        titleBox.getChildren().add(menuButton);
        titleBox.getChildren().add(createWatchingBadge(row, false));

        List<Label> cardLabels = new ArrayList<>();
        cardLabels.add(title);
        cardLabels.add(meta);
        root.getChildren().addAll(titleBox, meta);
        root.getProperties().put(KEY_CARD_LABELS, cardLabels);
        addRightClickContextMenu(row, root);
        configureCardHoverReveal(root);
        root.focusedProperty().addListener((_, _, focused) -> {
            if (Boolean.TRUE.equals(focused)) {
                setSelectedEpisodeCard(root);
            }
        });
        root.addEventFilter(javafx.scene.input.MouseEvent.MOUSE_CLICKED, event -> {
            if (event.getButton() != MouseButton.PRIMARY) {
                return;
            }
            setSelectedEpisodeCard(root);
            root.requestFocus();
            if (event.getClickCount() == 2) {
                event.consume();
                play(row, ConfigurationService.getInstance().read().getDefaultPlayerPath());
            }
            event.consume();
        });
        return root;
    }

    private ContextMenu createEpisodeContextMenu(EpisodeItem item, Button owner) {
        ContextMenu menu = new ContextMenu();
        UiI18n.preparePopupControl(menu, owner);
        populateEpisodeContextMenu(menu, item);
        return menu;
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

    private List<EpisodeItem> selectedEpisodesForMenuButton(EpisodeItem item) {
        if (item == null) {
            return List.of();
        }
        List<EpisodeItem> selectedItems = new ArrayList<>(renderedCardsByItem.keySet());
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
        // Clear selection logic - for now we'll just reset the selected episode card
        setSelectedEpisodeCard(null);
    }

    private void handleEpisodeNavigationKeyPressed(KeyEvent event) {
        List<VBox> cards = episodeCards();
        if (cards.isEmpty()) {
            return;
        }
        int currentIndex = selectedEpisodeCard == null ? -1 : cards.indexOf(selectedEpisodeCard);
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

    private List<VBox> episodeCards() {
        return cardsContainer.getChildren().stream()
                .filter(VBox.class::isInstance)
                .map(VBox.class::cast)
                .filter(VBox::isFocusTraversable)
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
        List<VBox> cards = episodeCards();
        if (cards.isEmpty() || !isDisplayable()) {
            return;
        }
        VBox target = selectedEpisodeCard != null && cards.contains(selectedEpisodeCard)
                ? selectedEpisodeCard
                : cards.getFirst();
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

    private void focusEpisodeCard(VBox card) {
        if (card == null) {
            return;
        }
        setSelectedEpisodeCard(card);
            card.requestFocus();
        scrollEpisodeCardIntoView(card);
    }

    private void scrollEpisodeCardIntoView(VBox card) {
        if (card == null || cardsContainer.getChildren().isEmpty()) {
            return;
        }
        double viewportHeight = cardsScroll.getViewportBounds().getHeight();
        double contentHeight = bodyContainer.getBoundsInLocal().getHeight();
        double scrollableHeight = contentHeight - viewportHeight;
        if (viewportHeight <= 0 || scrollableHeight <= 0) {
            return;
        }
        Bounds boundsInScene = card.localToScene(card.getBoundsInLocal());
        Bounds bounds = bodyContainer.sceneToLocal(boundsInScene);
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

    private String drawerEpisodeMeta(EpisodeItem row) {
        List<String> parts = new ArrayList<>();
        if (row == null) {
            return "";
        }
        if (!isBlank(row.getReleaseDate())) {
            parts.add(I18n.tr(I18N_AUTO_RELEASE_PREFIX, shortDateOnly(row.getReleaseDate())));
        }
        String formattedRating = StringUtils.formatRating(row.getRating());
        if (!isBlank(formattedRating)) {
            parts.add(I18n.tr("autoRatingPrefix", formattedRating));
        }
        return String.join(" · ", parts);
    }

    private ImageView createEpisodePoster(EpisodeItem row) {
        ImageView poster = new ImageView();
        poster.setFitWidth(EPISODE_POSTER_FIT_WIDTH);
        poster.setFitHeight(EPISODE_POSTER_FIT_HEIGHT);
        poster.setPreserveRatio(true);
        poster.setSmooth(true);
        refreshEpisodePoster(poster, row);
        row.logoProperty().addListener((obs, oldValue, newValue) -> refreshEpisodePoster(poster, row));
        return poster;
    }

    private void refreshEpisodePoster(ImageView poster, EpisodeItem row) {
        if (poster == null) {
            return;
        }
        String posterUrl = resolveEpisodePosterUrl(row, "");
        if (isBlank(posterUrl)) {
            poster.setImage(null);
            return;
        }
        loadEpisodePoster(poster, row, posterUrl);
    }

    private void loadEpisodePoster(ImageView poster, EpisodeItem row, String posterUrl) {
        ImageCacheManager.loadImageAsync(posterUrl, EPISODE_CACHE, null,
                ImageCacheManager.ImageProfile.MEDIA_ARTWORK).thenAccept(image -> Platform.runLater(() -> {
                String currentPrimaryUrl = resolveEpisodePosterUrl(row, "");
                if (!posterUrl.equals(currentPrimaryUrl) && !posterUrl.equals(resolveEpisodePosterUrl(row, currentPrimaryUrl))) {
                    return;
                }
                if (image != null) {
                    poster.setImage(image);
                    poster.setViewport(null);
                    poster.setPreserveRatio(true);
                    cardsWindowDirty = true;
                    scheduleCardWindowUpdate();
                    return;
                }

                String fallbackUrl = resolveEpisodePosterUrl(row, posterUrl);
                if (!isBlank(fallbackUrl) && !fallbackUrl.equals(posterUrl)) {
                    loadEpisodePoster(poster, row, fallbackUrl);
                    return;
                }
                poster.setImage(null);
            }));
    }

    private String resolveEpisodePosterUrl(EpisodeItem row, String excludedUrl) {
        String excluded = sanitizePosterUrl(excludedUrl);
        String primary = row == null ? "" : sanitizePosterUrl(row.getLogo());
        if (!isBlank(primary) && !primary.equals(excluded)) {
            return primary;
        }
        String cover = sanitizePosterUrl(normalizeImageUrl(seasonInfo.optString(KEY_COVER, "")));
        if (!isBlank(cover) && !cover.equals(excluded)) {
            return cover;
        }
        return allEpisodeItems.stream()
                .map(EpisodeItem::getLogo)
                .map(this::sanitizePosterUrl)
                .filter(url -> !isBlank(url) && !url.equals(excluded))
                .findFirst()
                .orElse("");
    }

    private void setSelectedEpisodeCard(VBox current) {
        if (current == null) {
            selectedEpisodeCard = null;
            selectedEpisodeItem = null;
            return;
        }
        clearEpisodeCardSelections(current);
        applyCardSelection(current, true);
        selectedEpisodeCard = current;
        selectedEpisodeItem = renderedCardsByItem.entrySet().stream()
                .filter(e -> e.getValue() == current)
                .map(Map.Entry::getKey)
                .findFirst()
                .orElse(null);
    }

    private void clearEpisodeCardSelections(VBox except) {
        for (VBox card : episodeCards()) {
            if (card != except) {
                applyCardSelection(card, false);
            }
        }
        if (selectedEpisodeCard != null && selectedEpisodeCard != except) {
            applyCardSelection(selectedEpisodeCard, false);
        }
    }

    @SuppressWarnings("unchecked")
    private void applyCardSelection(VBox card, boolean selected) {
        if (card == null) {
            return;
        }
        updateStyle(card.getStyleClass(), STYLE_CLASS_SELECTED_CARD, selected);
        Object labelsObj = card.getProperties().get(KEY_CARD_LABELS);
        if (labelsObj instanceof List<?> labels) {
            for (Object labelObj : labels) {
                if (labelObj instanceof Label label) {
                    applyLabelSelection(label, selected);
                }
            }
        }
    }

    private void applyLabelSelection(Label label, boolean selected) {
        if (label == null) {
            return;
        }
        updateStyle(label.getStyleClass(), STYLE_CLASS_SELECTED_CARD_TEXT, selected);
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

    private ContextMenu addRightClickContextMenu(EpisodeItem item, Pane target) {
        if (target == null) {
            return new ContextMenu();
        }
        final ContextMenu rowMenu = new ContextMenu();
        UiI18n.preparePopupControl(rowMenu, target);
        rowMenu.setHideOnEscape(true);
        rowMenu.setAutoHide(true);
        target.setOnContextMenuRequested(event -> {
            VBox cardToFocus = target instanceof VBox vbox ? vbox : selectedEpisodeCard;
            if (cardToFocus != null) {
                focusEpisodeCard(cardToFocus);
            }
            populateEpisodeContextMenu(rowMenu, item);
            if (!rowMenu.getItems().isEmpty()) {
                rowMenu.show(target, event.getScreenX(), event.getScreenY());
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
        reloadEpisodesButton.getStyleClass().setAll(STYLE_CLASS_BUTTON);
        reloadEpisodesButton.setMinWidth(Region.USE_PREF_SIZE);
        reloadEpisodesButton.setMaxWidth(Region.USE_PREF_SIZE);
        reloadEpisodesButton.setOnAction(event -> reloadFromServer());
        updateReloadEpisodesButton();
    }

    private void updateReloadEpisodesButton() {
        reloadEpisodesButton.setText(reloadFromServerButtonText());
        reloadEpisodesButton.setDisable(reloadFromServerButtonDisabled());
        reloadEpisodesButton.setManaged(internalReloadControlVisible);
        reloadEpisodesButton.setVisible(internalReloadControlVisible);
    }

    private void triggerImdbLazyLoad() {
        if (imdbLoaded || imdbLoading) {
            return;
        }
        imdbLoading = true;
            Platform.runLater(this::applySeriesHeader);
        long generation = lifecycleGeneration.get();
        String title = firstNonBlank(seasonInfo.optString("name", ""), categoryTitle);
        String tmdb = seasonInfo.optString("tmdb", "");
        List<String> fuzzyHints = List.copyOf(buildImdbFuzzyHints(title));
        boolean submitted = WatchingNowMetadataExecutor.submit(() -> {
            JSONObject imdb = null;
            try {
                if (!isImdbTaskCurrent(generation)) {
                    return;
                }
                imdb = findImdbWithRetry(title, tmdb, fuzzyHints, 3);
            } finally {
                JSONObject resolvedMetadata = imdb;
                Platform.runLater(() -> {
                    if (isImdbTaskCurrent(generation) && resolvedMetadata != null) {
                        applyImdbMetadata(resolvedMetadata);
                    }
                    completeImdbLazyLoad(generation);
                });
            }
        });
        if (!submitted) {
            imdbLoading = false;
            applySeriesHeader();
        }
    }

    private void applyImdbMetadata(JSONObject imdb) {
        String imdbCover = normalizeImageUrl(imdb.optString(KEY_COVER, ""));
        if (!isBlank(imdbCover)) {
            imdb.put(KEY_COVER, imdbCover);
            seasonInfo.put(KEY_COVER, imdbCover);
        }
        mergeMissing(seasonInfo, imdb, "name");
        mergeMissing(seasonInfo, imdb, "plot");
        mergeMissing(seasonInfo, imdb, "cast");
        mergeMissing(seasonInfo, imdb, "director");
        mergeMissing(seasonInfo, imdb, "genre");
        mergeMissing(seasonInfo, imdb, KEY_RELEASE_DATE);
        String imdbRating = imdb.optString(KEY_RATING, "");
        if (!isBlank(imdbRating)) {
            seasonInfo.put(KEY_RATING, imdbRating);
        }
        mergeMissing(seasonInfo, imdb, "tmdb");
        mergeMissing(seasonInfo, imdb, "imdbUrl");
        JSONArray metadataRows = imdb.optJSONArray("episodesMeta");
        if (metadataRows != null && !metadataRows.isEmpty()) {
            episodeMetadataRows = new JSONArray(metadataRows.toString());
        }
        enrichEpisodesFromMeta(allEpisodeItems, episodeMetadataRows);
        playingIndicatorsByItem.values().forEach(indicator -> indicator.setVisible(false));
        renderedCardsByItem.clear();
        playingIndicatorsByItem.clear();
        cardsWindowDirty = true;
        applySeasonFilter();
    }

    private void completeImdbLazyLoad(long generation) {
        if (!isImdbTaskCurrent(generation)) {
            return;
        }
        imdbLoaded = true;
        imdbLoading = false;
        applySeriesHeader();
        applySeasonFilter();
        navigateToPendingEpisodeTarget();
    }

    private void navigateToPendingEpisodeTarget() {
        if (pendingTargetSeason == null) {
            return;
        }
        navigateToEpisodeTarget(pendingTargetSeason, pendingTargetEpisodeId, pendingTargetEpisodeNumber, pendingTargetEpisodeName);
        pendingTargetSeason = null;
        pendingTargetEpisodeId = null;
        pendingTargetEpisodeNumber = null;
        pendingTargetEpisodeName = null;
    }

    private boolean isImdbTaskCurrent(long generation) {
        return lifecycleGeneration.get() == generation;
    }

    @Override
    protected void releaseTransientState() {
        lifecycleGeneration.incrementAndGet();
        super.releaseTransientState();
        renderedCardsByItem.clear();
        playingIndicatorsByItem.clear();
        cardsContainer.getChildren().clear();
        seasonOptions = List.of();
        seasonPillBar.setItems(seasonOptions);
        selectedEpisodeCard = null;
        selectedEpisodeItem = null;
        currentFilteredEpisodes = List.of();
        estimatedCardHeight = 80;
        cardsWindowDirty = true;
        imdbLoaded = false;
        imdbLoading = false;
        episodeMetadataRows = null;
        imdbBadgeNode = null;
        setEpisodeLoadingOverlayVisible(false, null);
        seriesPosterNode.setImage(null);
        pendingTargetSeason = null;
        pendingTargetEpisodeId = null;
        pendingTargetEpisodeNumber = null;
        pendingTargetEpisodeName = null;
    }

    private void enrichEpisodesFromMeta(List<EpisodeItem> episodes, JSONArray metaRows) {
        if (episodes == null || episodes.isEmpty() || metaRows == null || metaRows.isEmpty()) {
            return;
        }
        EpisodeMetaIndex index = buildEpisodeMetaIndex(metaRows);

        for (EpisodeItem episode : episodes) {
            try {
                JSONObject meta = findEpisodeMeta(index, episode);
                if (meta == null) {
                    continue;
                }
                applyEpisodeMeta(episode, meta);
            } catch (Exception _) {
                // Skip malformed per-episode metadata rows and keep rendering the base episode item.
            }
        }
    }

    private EpisodeMetaIndex buildEpisodeMetaIndex(JSONArray metaRows) {
        Map<String, JSONObject> bySeasonEpisode = new HashMap<>();
        Map<String, JSONObject> byTitle = new HashMap<>();
        Map<String, JSONObject> byLooseTitle = new HashMap<>();
        Map<String, JSONObject> byEpisodeOnly = new HashMap<>();
        for (int i = 0; i < metaRows.length(); i++) {
            JSONObject row = metaRows.optJSONObject(i);
            if (row == null) continue;
            String season = normalizeNumber(row.optString("season", ""));
            String episodeNum = normalizedEpisodeNumber(row);
            if (!isBlank(season) && !isBlank(episodeNum)) {
                bySeasonEpisode.put(season + ":" + episodeNum, row);
            }
            if (!isBlank(episodeNum)) {
                byEpisodeOnly.putIfAbsent(episodeNum, row);
            }
            indexEpisodeTitle(byTitle, normalizeTitle(cleanEpisodeTitle(row.optString(KEY_TITLE, ""))), row);
            indexEpisodeTitle(byLooseTitle, normalizeTitle(extractLooseEpisodeTitle(row.optString(KEY_TITLE, ""))), row);
        }
        return new EpisodeMetaIndex(bySeasonEpisode, byTitle, byLooseTitle, byEpisodeOnly);
    }

    private void indexEpisodeTitle(Map<String, JSONObject> index, String key, JSONObject row) {
        if (!isBlank(key)) {
            index.put(key, row);
        }
    }

    private String normalizedEpisodeNumber(JSONObject row) {
        String episodeNum = normalizeNumber(row.optString("episodeNum", ""));
        if (isBlank(episodeNum)) {
            episodeNum = normalizeNumber(inferEpisodeNumberFromTitle(row.optString(KEY_TITLE, "")));
        }
        return episodeNum;
    }

    private JSONObject findEpisodeMeta(EpisodeMetaIndex index, EpisodeItem episode) {
        if (episode == null) {
            return null;
        }
        String sourceTitle = episodeMetadataTitle(episode);
        String normalizedSeason = normalizeNumber(episode.getSeason());
        String normalizedEpisode = normalizeNumber(firstNonBlank(episode.getEpisodeNumber(), inferEpisodeNumberFromTitle(sourceTitle)));
        JSONObject meta = index.bySeasonEpisode().get(normalizedSeason + ":" + normalizedEpisode);
        if (meta == null) {
            meta = index.byTitle().get(normalizeTitle(cleanEpisodeTitle(sourceTitle)));
        }
        if (meta == null) {
            meta = index.byLooseTitle().get(normalizeTitle(extractLooseEpisodeTitle(sourceTitle)));
        }
        if (meta == null && !isBlank(normalizedEpisode)) {
            meta = index.byEpisodeOnly().get(normalizedEpisode);
        }
        return meta;
    }

    private String episodeMetadataTitle(EpisodeItem episode) {
        if (episode == null) {
            return "";
        }
        String rawTitle = episode.getEpisode() != null ? safe(episode.getEpisode().getTitle()) : "";
        return firstNonBlank(rawTitle, episode.getEpisodeName());
    }

    private void applyEpisodeMeta(EpisodeItem episode, JSONObject meta) {
        String metaLogo = normalizeImageUrl(meta.optString("logo", ""));
        episode.setLogo(firstNonBlank(metaLogo, episode.getLogo()));
        episode.setPlot(firstNonBlank(
                meta.optString("plot", ""),
                meta.optString("description", ""),
                meta.optString("overview", ""),
                episode.getPlot()
        ));
        episode.setReleaseDate(firstNonBlank(episode.getReleaseDate(), meta.optString(KEY_RELEASE_DATE, "")));
        episode.setRating(firstNonBlank(episode.getRating(), meta.optString(KEY_RATING, "")));
    }

    private record EpisodeMetaIndex(
            Map<String, JSONObject> bySeasonEpisode,
            Map<String, JSONObject> byTitle,
            Map<String, JSONObject> byLooseTitle,
            Map<String, JSONObject> byEpisodeOnly
    ) {
    }

    private String extractLooseEpisodeTitle(String title) {
        String value = safe(title)
                .replaceAll("(?i)^.*?\\bS\\d{1,2}E\\d{1,3}\\b\\s*[-:]*\\s*", "")
                .replaceAll("(?i)^.*?\\bepisode\\s*\\d+\\b\\s*[-:]*\\s*", "")
                .replaceAll("(?i)^.*?\\b\\d{1,2}x\\d{1,3}\\b\\s*[-:]*\\s*", "")
                .trim();
        return isBlank(value) ? cleanEpisodeTitle(title) : value;
    }

    private String inferEpisodeNumberFromTitle(String title) {
        java.util.regex.Matcher m = EPISODE_PATTERN.matcher(safe(title));
        if (m.find()) {
            return normalizeNumber(firstNonBlank(m.group(1), m.group(2), m.group(3)));
        }
        java.util.regex.Matcher sxey = SXXEYY_PATTERN.matcher(safe(title));
        if (sxey.find()) {
            return normalizeNumber(sxey.group(2));
        }
        return "";
    }

    private JSONObject findImdbWithRetry(String title, String tmdb, List<String> hints, int maxAttempts) {
        int attempts = Math.max(1, maxAttempts);
        for (int attempt = 1; attempt <= attempts; attempt++) {
            try {
                JSONObject imdb = ImdbMetadataService.getInstance().findBestEffortDetails(title, tmdb, hints);
                if (imdb != null) {
                    return imdb;
                }
            } catch (Exception _) {
                // Ignore transient IMDb lookup failures and retry on the next attempt.
            }
            if (attempt < attempts) {
                try {
                    Thread.sleep(300L * attempt);
                } catch (InterruptedException _) {
                    Thread.currentThread().interrupt();
                    break;
                }
            }
        }
        return null;
    }

    private List<String> buildImdbFuzzyHints(String title) {
        LinkedHashMap<String, Boolean> ordered = new LinkedHashMap<>();
        addHint(ordered, title);
        addHint(ordered, categoryTitle);
        addHint(ordered, seasonInfo.optString("name", ""));
        addHint(ordered, seasonInfo.optString("plot", ""));
        String year = extractYear(firstNonBlank(
                seasonInfo.optString(KEY_RELEASE_DATE, ""),
                allEpisodeItems.stream().map(EpisodeItem::getReleaseDate).filter(v -> !isBlank(v)).findFirst().orElse("")
        ));
        if (!isBlank(year)) {
            addHint(ordered, title + " " + year);
            addHint(ordered, categoryTitle + " " + year);
        }
        for (EpisodeItem episode : allEpisodeItems.stream().limit(6).toList()) {
            addHint(ordered, cleanEpisodeTitle(episode.getEpisodeName()));
        }
        return new ArrayList<>(ordered.keySet());
    }

    private void addHint(Map<String, Boolean> ordered, String value) {
        if (ordered == null || isBlank(value)) {
            return;
        }
        String cleaned = value
                .replaceAll("(?i)\\b(4k|8k|uhd|fhd|hd|sd|series|movie|complete)\\b", " ")
                .replaceAll("(?i)\\bs\\d{1,2}e\\d{1,3}\\b", " ")
                .replaceAll("[\\[\\]{}()]+", " ")
                .replaceAll("\\s+", " ")
                .trim();
        if (!isBlank(cleaned) && cleaned.length() >= 2) {
            ordered.putIfAbsent(cleaned, Boolean.TRUE);
        }
    }

    private String extractYear(String value) {
        if (isBlank(value)) {
            return "";
        }
        java.util.regex.Matcher matcher = java.util.regex.Pattern.compile("\\b(19|20)\\d{2}\\b").matcher(value);
        return matcher.find() ? matcher.group() : "";
    }
}
