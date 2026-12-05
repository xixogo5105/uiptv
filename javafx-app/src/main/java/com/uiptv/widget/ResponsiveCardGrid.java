package com.uiptv.widget;

import com.uiptv.ui.util.UiI18n;
import javafx.animation.PauseTransition;
import javafx.application.Platform;
import javafx.beans.value.ChangeListener;
import javafx.collections.FXCollections;
import javafx.collections.ListChangeListener;
import javafx.collections.ObservableList;
import javafx.css.PseudoClass;
import javafx.geometry.Bounds;
import javafx.geometry.Insets;
import javafx.geometry.Pos;
import javafx.scene.Node;
import javafx.scene.Parent;
import javafx.scene.SnapshotParameters;
import javafx.scene.control.ButtonBase;
import javafx.scene.control.ComboBoxBase;
import javafx.scene.control.ContextMenu;
import javafx.scene.control.Label;
import javafx.scene.control.ScrollPane;
import javafx.scene.control.TextInputControl;
import javafx.scene.input.*;
import javafx.scene.layout.GridPane;
import javafx.scene.layout.HBox;
import javafx.scene.layout.Pane;
import javafx.scene.layout.Region;
import javafx.scene.layout.StackPane;

import java.lang.ref.WeakReference;
import java.util.*;
import java.util.function.Consumer;
import java.util.function.Function;

public class ResponsiveCardGrid<T> extends StackPane {
    @FunctionalInterface
    public interface ContextMenuFactory<T> {
        ContextMenu create(T item, List<T> selectedItems, Node owner);
    }

    private static final String SELECTED_STYLE_CLASS = "selected";
    private static final DataFormat CARD_INDEX_FORMAT = new DataFormat("application/x-uiptv-responsive-card-index");
    private static final PseudoClass SELECTED_PSEUDO_CLASS = PseudoClass.getPseudoClass(SELECTED_STYLE_CLASS);
    private static final PseudoClass ACTIVATED_PSEUDO_CLASS = PseudoClass.getPseudoClass("activated");
    private static final double DEFAULT_MIN_CARD_WIDTH = 220;
    private static final double DEFAULT_MAX_CARD_WIDTH = 320;
    private static final double DEFAULT_HORIZONTAL_GAP = 14;
    private static final double DEFAULT_VERTICAL_GAP = 12;
    private static final double INLINE_INDICATOR_GAP = 4;
    private static final double INLINE_INDICATOR_RIGHT_MARGIN = 2;
    private static final String CHANNEL_CARD_TITLE_ACTIONS_STYLE_CLASS = "channel-card-title-actions";
    private static final String BOOKMARK_CARD_TITLE_TRAILING_STYLE_CLASS = "bookmark-card-title-trailing";
    private static WeakReference<ResponsiveCardGrid<?>> activePlayingIndicatorGrid = new WeakReference<>(null);
    private static final double SCROLL_VISIBILITY_TOLERANCE = 4.0;
    private static final int DEFAULT_VIRTUALIZATION_THRESHOLD =
            Integer.getInteger("uiptv.cardGrid.virtualizationThreshold", 100);
    /**
     * Max time spent constructing cards within a single FX pulse during an incremental
     * append. Beyond this the remaining cards are deferred to the next pulse so the UI
     * keeps processing input (and repainting the mouse) instead of blocking.
     */
    private static final long CARD_BUILD_PULSE_BUDGET_NANOS =
            Long.getLong("uiptv.cardGrid.cardBuildPulseBudgetNanos", 8_000_000L);
    private static final int DEFAULT_VIRTUAL_ROW_BUFFER =
            Integer.getInteger("uiptv.cardGrid.virtualRowBuffer", 6);
    private static final double DEFAULT_VIRTUAL_VIEWPORT_HEIGHT = 900;
    private static final double MIN_VIRTUAL_CARD_HEIGHT = 32;

    private final Function<T, Region> cardFactory;
    private final boolean playingIndicatorEnabled;
    private final GridPane cardPane = new GridPane();
    private final StackPane placeholder = new StackPane();
    private final Label placeholderLabel = new Label();
    private final Map<T, Region> cardsByItem = new LinkedHashMap<>();
    // Cards capture item-specific click handlers, so they cannot safely be reused
    // for another item. Retain a small LRU for nearby rows instead of recreating
    // them on every scroll tick; the cap keeps long catalogues memory-bounded.
    private final LinkedHashMap<T, Region> detachedCardsByItem = new LinkedHashMap<>(64, 0.75f, true);
    private final ObservableList<T> selectedItemsInternal = FXCollections.observableArrayList();
    private final ObservableList<T> selectedItems = FXCollections.unmodifiableObservableList(selectedItemsInternal);
    private final ListChangeListener<T> itemChangeListener = this::handleItemsChanged;
    private final ChangeListener<Number> virtualScrollValueListener = (_, _, _) -> {
        onScrollActive();
        scheduleVirtualWindowUpdate();
    };
    private final ChangeListener<Bounds> virtualViewportBoundsListener = (_, _, _) -> {
        scheduleVirtualWindowUpdate();
    };
    private final ChangeListener<Boolean> ancestorVisibilityListener = (_, _, _) -> refreshPlayingCardIndicators();
    private final ChangeListener<Parent> ancestorParentListener = (_, _, _) -> refreshVisibilityObservers();
    private final Set<Node> visibilityObservedNodes = Collections.newSetFromMap(new IdentityHashMap<>());
    private ObservableList<T> items = FXCollections.observableArrayList();
    private ContextMenuFactory<T> contextMenuFactory;
    private Consumer<T> itemActivatedHandler;
    private Consumer<List<T>> itemsReorderedHandler;
    private T focusedItem;
    private T activatedItem;
    private T anchorItem;
    private T mousePressedSelectionItem;
    private int focusedItemIndex = -1;
    private boolean reorderEnabled;
    private boolean mouseSelectionInProgress;
    private boolean suppressFocusSelection;
    /** True while a caller streams items in incrementally, to skip costly full-card restyles. */
    private boolean appendInProgress;
    private long cardBuildGeneration;
    private boolean singleColumn;
    private boolean virtualizationEnabled = true;
    private boolean detachedCardCachingEnabled;
    private boolean virtualizedActive;
    private boolean epgCardSizingEnabled;
    private boolean virtualWindowUpdateQueued;
    private boolean virtualWindowUpdateInProgress;
    private boolean virtualCardHeightMeasurementQueued;
    private int columnCount = 1;
    private int virtualizationThreshold = DEFAULT_VIRTUALIZATION_THRESHOLD;
    private int virtualRowBuffer = DEFAULT_VIRTUAL_ROW_BUFFER;
    private int firstRenderedIndex = -1;
    private int lastRenderedExclusive = -1;
    private double minCardWidth = DEFAULT_MIN_CARD_WIDTH;
    private double maxCardWidth = DEFAULT_MAX_CARD_WIDTH;
    private double cardMinHeight = 76;
    private double horizontalGap = DEFAULT_HORIZONTAL_GAP;
    private double verticalGap = DEFAULT_VERTICAL_GAP;
    private double computedCardWidth = DEFAULT_MIN_CARD_WIDTH;
    private double measuredVirtualCardHeight;
    private double virtualContentHeight;
    private double renderedCardWidth = -1;
    private double renderedTranslateY = -1;
    private ScrollPane virtualScrollPane;
    private int scrollRestoreGeneration;
    private final PauseTransition scrollSettleTimer = new PauseTransition(javafx.util.Duration.millis(150));
    private Consumer<Region> cardDisposer;
    private static final int MAX_DETACHED_CARD_CACHE =
            Integer.getInteger("uiptv.cardGrid.detachedCardCache", 160);

    public ResponsiveCardGrid(Function<T, Region> cardFactory) {
        this(cardFactory, false);
    }

    public ResponsiveCardGrid(Function<T, Region> cardFactory, boolean playingIndicatorEnabled) {
        this.cardFactory = Objects.requireNonNull(cardFactory, "cardFactory");
        this.playingIndicatorEnabled = playingIndicatorEnabled;
        getStyleClass().add("uiptv-responsive-card-grid");
        UiRenderQuality.optimizeLayout(this);
        setFocusTraversable(true);
        setMinSize(0, 0);
        setMaxSize(Double.MAX_VALUE, Double.MAX_VALUE);

        cardPane.getStyleClass().add("uiptv-responsive-card-flow");
        UiRenderQuality.optimizeLayout(cardPane);
        cardPane.setPadding(new Insets(2, 2, 18, 2));
        cardPane.setHgap(horizontalGap);
        cardPane.setVgap(verticalGap);
        cardPane.setMinSize(0, 0);
        cardPane.setMaxSize(Double.MAX_VALUE, Double.MAX_VALUE);

        placeholder.getStyleClass().add("uiptv-responsive-card-placeholder");
        placeholderLabel.getStyleClass().add("uiptv-responsive-card-placeholder-label");
        UiRenderQuality.optimizeTextNode(placeholderLabel);
        placeholder.setVisible(false);
        placeholder.setManaged(false);

        getChildren().addAll(cardPane, placeholder);
        items.addListener(itemChangeListener);
        widthProperty().addListener((_, _, _) -> updateCardWidths());
        parentProperty().addListener((_, _, _) -> scheduleVirtualScrollPaneHook());
        sceneProperty().addListener((_, _, newScene) -> {
            refreshVisibilityObservers();
            if (newScene != null) {
                scheduleInitialItemFocus();
                scheduleVirtualScrollPaneHook();
            } else {
                detachVirtualScrollPane();
            }
        });
        refreshVisibilityObservers();
        visibleProperty().addListener((_, _, visible) -> {
            if (Boolean.TRUE.equals(visible)) {
                scheduleInitialItemFocus();
            }
        });
        scrollSettleTimer.setOnFinished(_ -> onScrollSettled());
        addEventFilter(KeyEvent.KEY_PRESSED, this::handleGridTabTraversalKeyPressed);
        addEventHandler(KeyEvent.KEY_PRESSED, this::handleNavigationKeyPressed);
        rebuildCards();
    }

    public void setItems(ObservableList<T> items) {
        this.items.removeListener(itemChangeListener);
        this.items = items == null ? FXCollections.observableArrayList() : items;
        this.items.addListener(itemChangeListener);
        if (activatedItem != null && !this.items.contains(activatedItem)) {
            activatedItem = null;
        }
        measuredVirtualCardHeight = 0;
        rebuildCards();
    }

    public ObservableList<T> getItems() {
        return items;
    }

    public ObservableList<T> getSelectedItems() {
        return selectedItems;
    }

    public T getFocusedItem() {
        if (focusedItem != null && items.contains(focusedItem)) {
            return focusedItem;
        }
        return selectedItems.isEmpty() ? null : selectedItems.getFirst();
    }

    public void setPlaceholderText(String text) {
        String safeText = text == null ? "" : text;
        placeholderLabel.setText(safeText);
        if (safeText.isBlank()) {
            placeholder.getChildren().clear();
        } else {
            placeholder.getChildren().setAll(placeholderLabel);
        }
        updatePlaceholderVisibility();
    }

    public void setPlaceholderNode(Node node) {
        if (node == null) {
            placeholder.getChildren().clear();
        } else {
            placeholder.getChildren().setAll(node);
        }
        updatePlaceholderVisibility();
    }

    public void setContextMenuFactory(ContextMenuFactory<T> contextMenuFactory) {
        this.contextMenuFactory = contextMenuFactory;
    }

    public void setOnItemActivated(Consumer<T> itemActivatedHandler) {
        this.itemActivatedHandler = itemActivatedHandler;
    }

    public void setSingleColumn(boolean singleColumn) {
        if (this.singleColumn == singleColumn) {
            return;
        }
        this.singleColumn = singleColumn;
        updateCardWidths();
    }

    public void setVirtualizationEnabled(boolean virtualizationEnabled) {
        if (this.virtualizationEnabled == virtualizationEnabled) {
            return;
        }
        this.virtualizationEnabled = virtualizationEnabled;
        rebuildCards();
    }

    /**
     * Retain recently off-screen cards for item-specific card factories. Disabled
     * by default to preserve the lightweight grid behaviour outside long media
     * catalogues.
     */
    public void setDetachedCardCachingEnabled(boolean enabled) {
        if (detachedCardCachingEnabled == enabled) {
            return;
        }
        detachedCardCachingEnabled = enabled;
        if (!enabled) {
            disposeDetachedCards();
        }
    }

    public void setVirtualizationThreshold(int virtualizationThreshold) {
        int safeThreshold = Math.max(1, virtualizationThreshold);
        if (this.virtualizationThreshold == safeThreshold) {
            return;
        }
        this.virtualizationThreshold = safeThreshold;
        rebuildCards();
    }

    public void setLowVirtualizationThreshold() {
        if (this.virtualizationThreshold > 50) {
            this.virtualizationThreshold = 50;
            rebuildCards();
        }
    }

    public void setMediumVirtualizationThreshold() {
        if (this.virtualizationThreshold > 100) {
            this.virtualizationThreshold = 100;
            rebuildCards();
        }
    }

    public void setHighVirtualizationThreshold() {
        if (this.virtualizationThreshold > 200) {
            this.virtualizationThreshold = 200;
            rebuildCards();
        }
    }

    public void setVirtualRowBuffer(int virtualRowBuffer) {
        this.virtualRowBuffer = Math.max(1, virtualRowBuffer);
        scheduleVirtualWindowUpdate();
    }

    public void setOnItemsReordered(Consumer<List<T>> itemsReorderedHandler) {
        this.itemsReorderedHandler = itemsReorderedHandler;
    }

    public void setReorderEnabled(boolean reorderEnabled) {
        this.reorderEnabled = reorderEnabled;
        rebuildCards();
    }

    public void setCardWidthRange(double minCardWidth, double maxCardWidth) {
        this.minCardWidth = Math.max(120, minCardWidth);
        this.maxCardWidth = Math.max(this.minCardWidth, maxCardWidth);
        updateCardWidths();
    }

    public void setGaps(double horizontalGap, double verticalGap) {
        this.horizontalGap = Math.max(0, horizontalGap);
        this.verticalGap = Math.max(0, verticalGap);
        cardPane.setHgap(this.horizontalGap);
        cardPane.setVgap(this.verticalGap);
        updateCardWidths();
    }

    public void setCardMinHeight(double cardMinHeight) {
        this.cardMinHeight = Math.max(24, cardMinHeight);
        measuredVirtualCardHeight = 0;
        for (Region card : cardsByItem.values()) {
            card.setMinHeight(requiredCardMinHeight(card, this.cardMinHeight));
        }
        updateCardWidths();
        requestCardHeightMeasurement();
    }

    public void setEpgCardSizingEnabled(boolean enabled) {
        if (epgCardSizingEnabled == enabled) {
            return;
        }
        epgCardSizingEnabled = enabled;
        measuredVirtualCardHeight = 0;
        for (Region card : cardsByItem.values()) {
            card.setMinHeight(requiredCardMinHeight(card, cardMinHeight));
        }
        updateCardWidths();
        requestCardHeightMeasurement();
    }

    public void setCardDisposer(Consumer<Region> cardDisposer) {
        this.cardDisposer = cardDisposer;
    }

    public void refresh() {
        rebuildCards();
    }

    public void requestContentFocus() {
        ensureInitialSelection();
        scheduleInitialItemFocus();
    }

    /**
     * Marks the start of an incremental (streamed) item load. While active, appending
     * items skips the per-card selection restyle and placeholder churn, which would
     * otherwise repaint every existing card once per batch. Callers must pair this with
     * {@link #endIncrementalLoad()}.
     */
    public void beginIncrementalLoad() {
        appendInProgress = true;
    }

    public void endIncrementalLoad() {
        appendInProgress = false;
    }

    /** Runs {@code action} with incremental-load optimizations enabled. */
    public void duringIncrementalLoad(Runnable action) {
        beginIncrementalLoad();
        try {
            action.run();
        } finally {
            endIncrementalLoad();
        }
    }

    public void scrollFocusedItemIntoView() {
        T target = getFocusedItem();
        if (target == null) {
            return;
        }
        scrollItemIntoViewAfterLayout(target, 2);
    }

    public boolean handleNavigationKey(KeyEvent event) {
        if (event == null) {
            return false;
        }
        boolean consumedBefore = event.isConsumed();
        handleNavigationKeyPressed(event);
        return !consumedBefore && event.isConsumed();
    }

    public void clearSelection() {
        selectedItemsInternal.clear();
        anchorItem = null;
        focusedItem = null;
        focusedItemIndex = -1;
        updateSelectionStyles();
    }

    public void selectItems(Collection<T> itemsToSelect) {
        selectedItemsInternal.clear();
        if (itemsToSelect != null) {
            for (T item : itemsToSelect) {
                if (items.contains(item) && !selectedItems.contains(item)) {
                    selectedItemsInternal.add(item);
                }
            }
        }
        focusedItem = selectedItems.isEmpty() ? null : selectedItems.getLast();
        rememberFocusedIndex(focusedItem);
        anchorItem = focusedItem;
        updateSelectionStyles();
    }

    private void disposeAllCards() {
        if (cardDisposer != null) {
            for (Region card : cardsByItem.values()) {
                cardDisposer.accept(card);
            }
        }
        disposeDetachedCards();
    }

    private void disposeDetachedCards() {
        if (cardDisposer != null) {
            for (Region card : detachedCardsByItem.values()) {
                cardDisposer.accept(card);
            }
        }
        detachedCardsByItem.clear();
    }

    private void rebuildCards() {
        cardBuildGeneration++;
        pruneSelection();
        disposeAllCards();
        cardsByItem.clear();
        cardPane.getChildren().clear();
        firstRenderedIndex = -1;
        lastRenderedExclusive = -1;
        renderedCardWidth = -1;
        renderedTranslateY = -1;
        virtualizedActive = shouldUseVirtualization();
        if (virtualizedActive) {
            ensureInitialSelection();
            updatePlaceholderVisibility();
            updateCardWidths();
            updateVirtualContentHeight();
            installVirtualScrollPane();
            updateVirtualWindow();
            updateSelectionStyles();
            applyActivatedStyles(cardsByItem);
            applyActivatedStyles(detachedCardsByItem);
            scheduleInitialItemFocus();
            return;
        }
        clearVirtualContentLayout();
        updateCardWidths();
        // Same time-sliced build as the append path: a full rebuild during a large load
        // would otherwise block input in one burst.
        rebuildCardsTimeSliced(new ArrayList<>(items));
    }

    private void rebuildCardsTimeSliced(List<T> pending) {
        buildCardsChunked(0, pending, 0, cardBuildGeneration, () -> {
            updatePlaceholderVisibility();
            updateCardWidths();
            updateSelectionStyles();
            applyActivatedStyles(cardsByItem);
            ensureInitialSelection();
            refreshPlayingCardIndicators();
            scheduleInitialItemFocus();
        });
    }

    private void handleItemsChanged(ListChangeListener.Change<? extends T> change) {
        // A ListChangeListener.Change is a single-pass cursor: next() must be called before any
        // wasXxx() inspection, and the several wasXxx() methods may then be read in any order
        // until the cursor moves on. Inspecting it before the first next() throws
        // IllegalStateException("next() must be called before inspecting the Change") from
        // SingleChange.getPermutation()'s checkState(). Advance once up front so the append fast
        // path can inspect the change, and let the loop below carry on from the same position.
        boolean hasChange = change.next();
        if (hasChange && appendInProgress && change.wasAdded()
                && !change.wasPermutated() && !change.wasRemoved() && !change.wasUpdated()) {
            // Appending during a load must never tear down and rebuild the grid: disposeAllCards()
            // destroys every rendered card, so a full rebuild per batch repaints the whole
            // viewport repeatedly (visible mouse jerk). Create just the new cards instead.
            // getAddedSubList() is a live view that is invalid once this listener returns.
            List<T> added = new ArrayList<>(change.getAddedSubList());
            appendCardsDuringLoad(added);
            return;
        }
        if (virtualizedActive || shouldUseVirtualization()) {
            rebuildCards();
            return;
        }
        boolean changed = false;
        boolean appendedAsync = false;
        while (hasChange) {
            if (change.wasPermutated() || change.wasRemoved()) {
                rebuildCards();
                return;
            }
            if (change.wasUpdated()) {
                updateCards(change.getFrom(), change.getTo());
                changed = true;
            } else if (change.wasAdded()) {
                // Copy eagerly: getAddedSubList() is a live view that is invalid once this
                // listener returns, so deferred pulses would otherwise see an empty list.
                List<T> added = new ArrayList<>(change.getAddedSubList());
                // Finalisation is deferred to the completion callback so it runs once,
                // after every card exists (the build may span several FX pulses).
                insertCardsTimeSliced(change.getFrom(), added, this::onIncrementalAppendFinished);
                changed = true;
                appendedAsync = true;
            }
            hasChange = change.next();
        }
        if (!changed) {
            updatePlaceholderVisibility();
            return;
        }
        if (appendedAsync) {
            return;
        }
        pruneSelection();
        updatePlaceholderVisibility();
        updateCardWidths();
        // During a streaming/append load, skip the full-card selection sweep. Newly inserted
        // cards start unselected, so nothing needs restyling; the sweep only matters for
        // pre-existing cards. Repeated per-batch selection sweeps were causing visible
        // repaint churn (pseudoClassStateChanged on every card) and mouse jerk.
        if (!appendInProgress) {
            updateSelectionStyles();
        }
        ensureInitialSelection();
        scheduleInitialItemFocus();
    }

    /**
     * Builds cards for a batch, spreading the work over multiple FX pulses once the batch
     * is large. Constructing cards is the dominant cost of a bookmark load; doing it in one
     * blocking burst stops the window from processing input, which the user perceives as
     * mouse jerk. We cap time per pulse and yield in between.
     *
     * <p>{@code onComplete} runs exactly once, after every card has been created, so
     * layout/selection work is not applied against a half-built grid.</p>
     */
    private void insertCardsTimeSliced(int index, List<T> newItems, Runnable onComplete) {
        int start = Math.clamp(index, 0, cardPane.getChildren().size());
        buildCardsChunked(start, new ArrayList<>(newItems), 0, cardBuildGeneration, onComplete);
    }

    private void buildCardsChunked(int start, List<T> pending, int offset, long generation, Runnable onComplete) {
        // A newer rebuild owns the grid. An old batch would overlap its cards.
        if (generation != cardBuildGeneration) {
            return;
        }
        long deadline = System.nanoTime() + CARD_BUILD_PULSE_BUDGET_NANOS;
        while (offset < pending.size()) {
            if (offset > 0 && System.nanoTime() > deadline) {
                final int resumeAt = offset;
                Platform.runLater(() -> buildCardsChunked(start, pending, resumeAt, generation, onComplete));
                return;
            }
            T item = pending.get(offset);
            Region card = cardFactory.apply(item);
            configureCard(item, card);
            cardsByItem.put(item, card);
            int cardIndex = start + offset;
            GridPane.setColumnIndex(card, cardIndex % Math.max(1, columnCount));
            GridPane.setRowIndex(card, cardIndex / Math.max(1, columnCount));
            cardPane.getChildren().add(cardIndex, card);
            offset++;
        }
        onComplete.run();
    }

    /**
     * Appends newly streamed cards without tearing down the cards already on screen.
     *
     * <p>Card construction is left to the normal virtual-window render path, which creates
     * only what is visible and culls the rest. What this avoids is the full
     * {@link #rebuildCards()} per batch, whose {@code disposeAllCards()} destroys every
     * rendered card and forces a complete viewport repaint each time - the source of the
     * visible mouse jerk while a bookmark load streams in. Here we just refresh the
     * virtual window, which the scheduler already coalesces into a single pass.</p>
     */
    private void appendCardsDuringLoad(List<T> added) {
        if (added.isEmpty()) {
            return;
        }
        if (!virtualizedActive) {
            rebuildCards();
            return;
        }
        // Drop focus/selection indices that pointed past the previous end of the list.
        pruneSelection();
        scheduleVirtualWindowUpdate();
    }

    /** Finalises an incremental append once all its cards exist. */
    private void onIncrementalAppendFinished() {
        if (appendInProgress) {
            return;
        }
        pruneSelection();
        updatePlaceholderVisibility();
        updateCardWidths();
        updateSelectionStyles();
        ensureInitialSelection();
    }

    private void updateCards(int from, int to) {
        int start = Math.max(0, from);
        int end = Math.min(to, Math.min(items.size(), cardPane.getChildren().size()));
        int colCount = Math.max(1, columnCount);
        for (int index = start; index < end; index++) {
            T item = items.get(index);
            Node oldCardNode = cardPane.getChildren().get(index);
            if (oldCardNode instanceof Region oldCard && cardDisposer != null) {
                cardDisposer.accept(oldCard);
            }
            Region card = cardFactory.apply(item);
            configureCard(item, card);
            cardsByItem.put(item, card);
            GridPane.setColumnIndex(card, index % colCount);
            GridPane.setRowIndex(card, index / colCount);
            cardPane.getChildren().set(index, card);
        }
    }

    private boolean shouldUseVirtualization() {
        return virtualizationEnabled && items.size() >= virtualizationThreshold;
    }

    private void clearVirtualContentLayout() {
        detachVirtualScrollPane();
        virtualContentHeight = 0;
        measuredVirtualCardHeight = 0;
        cardPane.setTranslateY(0);
        setPrefHeight(Region.USE_COMPUTED_SIZE);
        setMinHeight(0);
    }

    private void scheduleVirtualScrollPaneHook() {
        if (!Platform.isFxApplicationThread()) {
            Platform.runLater(this::scheduleVirtualScrollPaneHook);
            return;
        }
        installVirtualScrollPane();
        Platform.runLater(this::installVirtualScrollPane);
    }

    private void installVirtualScrollPane() {
        if (!virtualizedActive || getScene() == null) {
            detachVirtualScrollPane();
            return;
        }
        ScrollPane scrollPane = findAncestorScrollPane();
        if (scrollPane == virtualScrollPane) {
            return;
        }
        detachVirtualScrollPane();
        virtualScrollPane = scrollPane;
        if (virtualScrollPane != null) {
            virtualScrollPane.vvalueProperty().addListener(virtualScrollValueListener);
            virtualScrollPane.viewportBoundsProperty().addListener(virtualViewportBoundsListener);
        }
        scheduleVirtualWindowUpdate();
    }

    private void detachVirtualScrollPane() {
        if (virtualScrollPane == null) {
            return;
        }
        scrollSettleTimer.stop();
        AsyncImageView.setScrolling(false);
        virtualScrollPane.vvalueProperty().removeListener(virtualScrollValueListener);
        virtualScrollPane.viewportBoundsProperty().removeListener(virtualViewportBoundsListener);
        virtualScrollPane = null;
    }

    private void scheduleVirtualWindowUpdate() {
        if (!virtualizedActive || virtualWindowUpdateQueued) {
            return;
        }
        virtualWindowUpdateQueued = true;
        Platform.runLater(() -> {
            virtualWindowUpdateQueued = false;
            updateVirtualWindowGuarded();
        });
    }

    private void onScrollActive() {
        scrollSettleTimer.stop();
        AsyncImageView.setScrolling(true);
        scrollSettleTimer.playFromStart();
    }

    private void onScrollSettled() {
        AsyncImageView.setScrolling(false);
    }

    private void updateVirtualWindowGuarded() {
        if (!virtualizedActive) {
            return;
        }
        if (virtualWindowUpdateInProgress) {
            scheduleVirtualWindowUpdate();
            return;
        }
        virtualWindowUpdateInProgress = true;
        try {
            updateVirtualWindow();
        } finally {
            virtualWindowUpdateInProgress = false;
        }
    }

    private void updateVirtualWindow() {
        if (!virtualizedActive) {
            return;
        }
        if (!shouldUseVirtualization()) {
            rebuildCards();
            return;
        }
        updateVirtualContentHeight();
        int totalRows = virtualRowCount();
        if (items.isEmpty() || totalRows <= 0) {
            renderVirtualWindow(0, 0, 0);
            return;
        }
        double viewportHeight = virtualViewportHeight();
        double scrollTop = virtualScrollTop(viewportHeight);
        Insets padding = cardPane.getPadding();
        double rowStride = virtualRowStride();
        double rowAreaTop = Math.max(0, scrollTop - padding.getTop());
        int firstVisibleRow = rowStride <= 0 ? 0 : (int) Math.floor(rowAreaTop / rowStride);
        int visibleRows = Math.max(1, (int) Math.ceil(viewportHeight / Math.max(1, rowStride)) + 1);
        int firstRow = Math.max(0, firstVisibleRow - virtualRowBuffer);
        int lastRow = Math.min(totalRows, firstVisibleRow + visibleRows + virtualRowBuffer);
        int firstIndex = Math.max(0, firstRow * Math.max(1, columnCount));
        int lastIndex = Math.min(items.size(), lastRow * Math.max(1, columnCount));
        renderVirtualWindow(firstIndex, lastIndex, firstRow * rowStride);
    }

    private void renderVirtualWindow(int firstIndex, int lastIndex, double translateY) {
        int safeFirst = Math.clamp(firstIndex, 0, items.size());
        int safeLast = Math.clamp(lastIndex, safeFirst, items.size());
        if (safeFirst == firstRenderedIndex
                && safeLast == lastRenderedExclusive
                && Math.abs(renderedCardWidth - computedCardWidth) < 0.5
                && Math.abs(renderedTranslateY - translateY) < 0.5) {
            return;
        }
        Set<T> retainedItems = retainedItems(safeFirst, safeLast);
        cacheDetachedCards(evictCards(retainedItems));

        List<Node> renderedCards = renderCards(safeFirst, safeLast);
        // Keep overlapping cards attached. setAll detaches even retained children, which
        // re-runs their scene listeners, EPG rendering, CSS and image lifecycle on scroll.
        Set<Node> retainedNodes = new HashSet<>(renderedCards);
        cardPane.getChildren().removeIf(node -> !retainedNodes.contains(node));
        for (int index = 0; index < renderedCards.size(); index++) {
            Node card = renderedCards.get(index);
            if (index < cardPane.getChildren().size() && cardPane.getChildren().get(index) == card) continue;
            cardPane.getChildren().remove(card);
            cardPane.getChildren().add(index, card);
        }
        refreshPlayingCardIndicators();
        firstRenderedIndex = safeFirst;
        lastRenderedExclusive = safeLast;
        renderedCardWidth = computedCardWidth;
        renderedTranslateY = translateY;
        cardPane.setTranslateY(translateY);
        updateSelectionStyles();
        applyActivatedStyles(cardsByItem);
        applyActivatedStyles(detachedCardsByItem);
        requestCardHeightMeasurement();
    }

    private Set<T> retainedItems(int first, int last) {
        Set<T> retained = new HashSet<>();
        for (int index = first; index < last; index++) retained.add(items.get(index));
        return retained;
    }

    private List<Map.Entry<T, Region>> evictCards(Set<T> retainedItems) {
        List<Map.Entry<T, Region>> evicted = cardsByItem.entrySet().stream()
                .filter(entry -> !retainedItems.contains(entry.getKey())).toList();
        cardsByItem.entrySet().removeIf(entry -> !retainedItems.contains(entry.getKey()));
        for (Map.Entry<T, Region> entry : evicted) {
            concealHoverActionsIn(entry.getValue());
            updatePlayingCardIndicator(entry.getValue(), false);
        }
        return evicted;
    }

    private void cacheDetachedCards(List<Map.Entry<T, Region>> evicted) {
        if (detachedCardCachingEnabled) {
            evicted.forEach(entry -> detachedCardsByItem.put(entry.getKey(), entry.getValue()));
            trimDetachedCardCache();
        } else if (cardDisposer != null) {
            evicted.forEach(entry -> cardDisposer.accept(entry.getValue()));
        }
    }

    private List<Node> renderCards(int first, int last) {
        List<Node> rendered = new ArrayList<>(last - first);
        for (int index = first; index < last; index++) {
            T item = items.get(index);
            Region card = cardsByItem.get(item);
            if (card == null) card = obtainCard(item);
            applyComputedCardWidth(card);
            int gridIndex = index - first;
            GridPane.setColumnIndex(card, gridIndex % columnCount);
            GridPane.setRowIndex(card, gridIndex / columnCount);
            rendered.add(card);
        }
        return rendered;
    }

    private Region obtainCard(T item) {
        Region card = detachedCardCachingEnabled ? detachedCardsByItem.remove(item) : null;
        if (card == null) {
            card = cardFactory.apply(item);
            configureCard(item, card);
        } else {
            card.pseudoClassStateChanged(ACTIVATED_PSEUDO_CLASS, Objects.equals(item, activatedItem));
            updatePlayingCardIndicator(card, false);
            concealHoverActionsIn(card);
        }
        cardsByItem.put(item, card);
        return card;
    }

    private void trimDetachedCardCache() {
        while (detachedCardsByItem.size() > MAX_DETACHED_CARD_CACHE) {
            Iterator<Map.Entry<T, Region>> iterator = detachedCardsByItem.entrySet().iterator();
            if (!iterator.hasNext()) {
                return;
            }
            Region card = iterator.next().getValue();
            iterator.remove();
            if (cardDisposer != null) {
                cardDisposer.accept(card);
            }
        }
    }

    /** Coalesced notification for asynchronously loaded card content, never a layout-pulse listener. */
    public void requestCardHeightMeasurement() {
        if (!virtualizedActive || cardsByItem.isEmpty() || virtualCardHeightMeasurementQueued) {
            return;
        }
        virtualCardHeightMeasurementQueued = true;
        Platform.runLater(() -> {
            virtualCardHeightMeasurementQueued = false;
            measureRenderedVirtualCardHeight();
        });
    }

    private void measureRenderedVirtualCardHeight() {
        if (!virtualizedActive || cardsByItem.isEmpty()) {
            return;
        }
        double maxHeight = 0;
        for (Region card : cardsByItem.values()) {
            // Allocated bounds still describe the old row when EPG arrives. Measure
            // width-dependent preferred content, not that stale allocation.
            maxHeight = Math.max(maxHeight, requiredCardMinHeight(card,
                    Math.max(cardMinHeight, Math.ceil(card.prefHeight(computedCardWidth)))));
        }
        double measured = Math.max(cardMinHeight, Math.ceil(maxHeight));
        if (measured <= 0 || measured <= measuredVirtualCardHeight + 1) {
            return;
        }
        measuredVirtualCardHeight = measured;
        cardsByItem.values().forEach(card -> card.setMinHeight(virtualCardHeight()));
        updateVirtualContentHeight();
        scheduleVirtualWindowUpdate();
    }

    private void updateVirtualContentHeight() {
        if (!virtualizedActive) {
            return;
        }
        Insets padding = cardPane.getPadding();
        int rows = virtualRowCount();
        double cardHeight = virtualCardHeight();
        double height = padding.getTop() + padding.getBottom();
        if (rows > 0) {
            height += (rows * cardHeight) + (Math.max(0, rows - 1) * verticalGap);
        }
        virtualContentHeight = Math.max(height, 0);
        setMinHeight(virtualContentHeight);
        setPrefHeight(virtualContentHeight);
    }

    private int virtualRowCount() {
        int columns = Math.max(1, columnCount);
        return items.isEmpty() ? 0 : (int) Math.ceil((double) items.size() / columns);
    }

    private double virtualCardHeight() {
        return Math.max(MIN_VIRTUAL_CARD_HEIGHT, Math.max(cardMinHeight, measuredVirtualCardHeight));
    }

    private double virtualRowStride() {
        return virtualCardHeight() + verticalGap;
    }

    private double virtualViewportHeight() {
        ScrollPane scrollPane = virtualScrollPane == null ? findAncestorScrollPane() : virtualScrollPane;
        if (scrollPane != null && scrollPane.getViewportBounds().getHeight() > 0) {
            return scrollPane.getViewportBounds().getHeight();
        }
        if (getHeight() > 0) {
            return getHeight();
        }
        return DEFAULT_VIRTUAL_VIEWPORT_HEIGHT;
    }

    private double virtualScrollTop(double viewportHeight) {
        ScrollPane scrollPane = virtualScrollPane == null ? findAncestorScrollPane() : virtualScrollPane;
        if (scrollPane == null) {
            return 0;
        }
        double scrollableHeight = Math.max(0, virtualContentHeight - viewportHeight);
        return clamp(scrollPane.getVvalue(), 0, 1) * scrollableHeight;
    }

    private void scrollItemIndexIntoEstimatedView(int itemIndex) {
        if (!virtualizedActive || itemIndex < 0 || itemIndex >= items.size()) {
            return;
        }
        updateVirtualContentHeight();
        ScrollPane scrollPane = virtualScrollPane == null ? findAncestorScrollPane() : virtualScrollPane;
        if (scrollPane == null) {
            int row = itemIndex / Math.max(1, columnCount);
            int firstRow = Math.max(0, row - virtualRowBuffer);
            int visibleRows = Math.max(1, (int) Math.ceil(DEFAULT_VIRTUAL_VIEWPORT_HEIGHT / Math.max(1, virtualRowStride())));
            renderVirtualWindow(
                    firstRow * Math.max(1, columnCount),
                    Math.min(items.size(), (firstRow + visibleRows + virtualRowBuffer) * Math.max(1, columnCount)),
                    firstRow * virtualRowStride());
            return;
        }
        double viewportHeight = virtualViewportHeight();
        double scrollableHeight = Math.max(0, virtualContentHeight - viewportHeight);
        if (scrollableHeight <= 0) {
            return;
        }
        Insets padding = cardPane.getPadding();
        int row = itemIndex / Math.max(1, columnCount);
        double itemTop = padding.getTop() + (row * virtualRowStride());
        double itemBottom = itemTop + virtualCardHeight();
        double currentTop = clamp(scrollPane.getVvalue(), 0, 1) * scrollableHeight;
        double currentBottom = currentTop + viewportHeight;
        double nextTop = currentTop;
        if (itemTop < currentTop) {
            nextTop = Math.max(0, itemTop - verticalGap);
        } else if (itemBottom > currentBottom) {
            nextTop = Math.min(scrollableHeight, itemBottom - viewportHeight + verticalGap);
        }
        scrollPane.setVvalue(clamp(nextTop / scrollableHeight, 0, 1));
    }

    private double clamp(double value, double min, double max) {
        return Math.clamp(value, min, max);
    }

    private void configureCard(T item, Region card) {
        if (!card.getStyleClass().contains("uiptv-responsive-card")) {
            card.getStyleClass().add("uiptv-responsive-card");
        }
        addPlayingCardIndicator(card);
        boolean activated = Objects.equals(item, activatedItem);
        card.pseudoClassStateChanged(ACTIVATED_PSEUDO_CLASS, activated);
        updatePlayingCardIndicator(card, activated);
        UiRenderQuality.optimizeLayout(card);
        card.setFocusTraversable(false);
        card.setMinHeight(requiredCardMinHeight(card, cardMinHeight));
        card.setMaxWidth(maxCardWidth);

        card.addEventHandler(MouseEvent.MOUSE_PRESSED, event -> {
            mouseSelectionInProgress = true;
            if (event.getButton() == MouseButton.SECONDARY) {
                requestGridFocusPreservingScroll();
                normalizeContextSelection(item);
            } else if (event.getButton() == MouseButton.PRIMARY && !isInteractiveChildEvent(card, event)) {
                requestGridFocusPreservingScroll();
                updateSelectionForClick(item, event);
                mousePressedSelectionItem = item;
            }
            Platform.runLater(() -> mouseSelectionInProgress = false);
        });
        card.focusedProperty().addListener((_, _, focused) -> {
            if (Boolean.TRUE.equals(focused) && !mouseSelectionInProgress && !suppressFocusSelection) {
                focusSelectionFromFocusEvent(item);
            }
        });
        card.addEventHandler(MouseEvent.MOUSE_CLICKED, event -> handleCardClicked(item, card, event));
        card.setOnContextMenuRequested(event -> showContextMenu(item, card, event));
        configureHoverRevealActions(card);
        if (reorderEnabled) {
            configureDragHandlers(item, card);
        }
        registerInteractiveChildFocusListeners(item, card);
    }

    private void addPlayingCardIndicator(Region card) {
        if (!playingIndicatorEnabled || !(card instanceof Pane pane)) {
            return;
        }
        PlayingCardIndicator indicator = new PlayingCardIndicator();
        HBox inlineRow = findInlineIndicatorRow(card);
        if (inlineRow != null) {
            indicator.setManaged(false);
            HBox.setMargin(indicator, new Insets(
                    0,
                    INLINE_INDICATOR_RIGHT_MARGIN,
                    0,
                    Math.max(0, INLINE_INDICATOR_GAP - inlineRow.getSpacing())));
            // Keep the hover-only action at the leading edge of the trailing icons. Place the
            // playing marker immediately before the bookmark so the marker never covers it.
            if (insertIndicatorBetweenTrailingActions(inlineRow, indicator)) {
                if (indicator.getParent().getStyleClass().contains(CHANNEL_CARD_TITLE_ACTIONS_STYLE_CLASS)) {
                    HBox.setMargin(indicator, Insets.EMPTY);
                }
                return;
            }
            int insertionIndex = inlineRow.getChildren().size();
            for (int index = 0; index < inlineRow.getChildren().size(); index++) {
                Node child = inlineRow.getChildren().get(index);
                if (child instanceof PlayMenuButton
                        || child.getStyleClass().contains("bookmark-play-menu-button")) {
                    insertionIndex = index + 1;
                    break;
                }
            }
            inlineRow.getChildren().add(insertionIndex, indicator);
            return;
        }
        indicator.setManaged(false);
        indicator.translateXProperty().bind(card.widthProperty().subtract(indicator.widthProperty()).subtract(16)
                .subtract(indicator.layoutXProperty()));
        indicator.translateYProperty().bind(card.heightProperty().subtract(indicator.heightProperty()).divide(2)
                .subtract(indicator.layoutYProperty()));
        pane.getChildren().add(indicator);
    }

    private boolean insertIndicatorBetweenTrailingActions(HBox inlineRow, PlayingCardIndicator indicator) {
        // The bookmark is the persistent rightmost action. Insert the recording dot
        // immediately before it, regardless of which trailing HBox owns the actions.
        if (insertBeforeBookmark(inlineRow, indicator)) {
            return true;
        }
        for (Node child : inlineRow.getChildren()) {
            if (child instanceof HBox group && insertIntoTrailingGroup(group, indicator)) {
                return true;
            }
        }
        return false;
    }

    private boolean insertIntoTrailingGroup(HBox group, PlayingCardIndicator indicator) {
        if (group.getStyleClass().contains(CHANNEL_CARD_TITLE_ACTIONS_STYLE_CLASS)) {
            insertAtLeadingActionPosition(group, indicator);
            return true;
        }
        if (!group.getStyleClass().contains(BOOKMARK_CARD_TITLE_TRAILING_STYLE_CLASS)) {
            return false;
        }
        for (int index = 0; index < group.getChildren().size(); index++) {
            Node child = group.getChildren().get(index);
            if (child instanceof HBox nested
                    && nested.getStyleClass().contains(CHANNEL_CARD_TITLE_ACTIONS_STYLE_CLASS)) {
                insertAtLeadingActionPosition(nested, indicator);
                return true;
            }
            if (isHoverAction(child)) {
                group.getChildren().add(index + 1, indicator);
                // This compact trailing group can contain a 24px menu button and a 14px
                // recording marker. Center both cells so their visible icons share a vertical center.
                group.setAlignment(Pos.CENTER_RIGHT);
                return true;
            }
        }
        return false;
    }

    private void insertAtLeadingActionPosition(HBox group, PlayingCardIndicator indicator) {
        group.getChildren().add(Math.min(1, group.getChildren().size()), indicator);
    }

    private boolean isHoverAction(Node node) {
        return node instanceof PlayMenuButton
                || node.getStyleClass().contains("bookmark-play-menu-button");
    }

    private boolean insertBeforeBookmark(Node node, PlayingCardIndicator indicator) {
        if (!(node instanceof Parent parent)) {
            return false;
        }
        List<Node> children = parent.getChildrenUnmodifiable();
        for (int index = 0; index < children.size(); index++) {
            Node child = children.get(index);
            if (isBookmarkInTrailingGroup(child, parent)) {
                ((Pane) parent).getChildren().add(index, indicator);
                return true;
            }
            if (insertBeforeBookmark(child, indicator)) {
                return true;
            }
        }
        return false;
    }

    private boolean isBookmarkInTrailingGroup(Node child, Parent parent) {
        if (!child.getStyleClass().contains("channel-bookmark-icon") || !(parent instanceof Pane)) {
            return false;
        }
        return parent.getStyleClass().contains(CHANNEL_CARD_TITLE_ACTIONS_STYLE_CLASS)
                || parent.getStyleClass().contains(BOOKMARK_CARD_TITLE_TRAILING_STYLE_CLASS);
    }

    private boolean normalizeInlineIndicatorActions(Region card, PlayingCardIndicator indicator) {
        HBox actionGroup = findNodeByStyle(card, CHANNEL_CARD_TITLE_ACTIONS_STYLE_CLASS, HBox.class);
        Node bookmark = findNodeByStyle(card, "channel-bookmark-icon", Node.class);
        if (actionGroup == null || bookmark == null || bookmark.getParent() != actionGroup) {
            return false;
        }
        if (indicator.getParent() instanceof Pane oldParent) {
            oldParent.getChildren().remove(indicator);
        }
        int bookmarkIndex = actionGroup.getChildren().indexOf(bookmark);
        if (bookmarkIndex < 0) {
            return false;
        }
        actionGroup.getChildren().add(bookmarkIndex, indicator);
        return true;
    }

    private <N extends Node> N findNodeByStyle(Node node, String styleClass, Class<N> type) {
        if (type.isInstance(node) && node.getStyleClass().contains(styleClass)) {
            return type.cast(node);
        }
        if (node instanceof Parent parent) {
            for (Node child : parent.getChildrenUnmodifiable()) {
                N found = findNodeByStyle(child, styleClass, type);
                if (found != null) {
                    return found;
                }
            }
        }
        return null;
    }

    private HBox findInlineIndicatorRow(Node node) {
        if (node instanceof HBox row && row.getStyleClass().contains("playing-indicator-inline-row")) {
            return row;
        }
        if (node instanceof Parent parent) {
            for (Node child : parent.getChildrenUnmodifiable()) {
                HBox row = findInlineIndicatorRow(child);
                if (row != null) {
                    return row;
                }
            }
        }
        return null;
    }

    private void updatePlayingCardIndicator(Region card, boolean activated) {
        if (!playingIndicatorEnabled) {
            return;
        }
        PlayingCardIndicator indicator = findPlayingCardIndicator(card);
        if (indicator == null) {
            return;
        }
        if (activated) {
            normalizeInlineIndicatorActions(card, indicator);
        }
        boolean visible = activated
                && isDisplayable()
                && card.isVisible()
                && isDescendantOf(card, cardPane);
        indicator.setManaged(visible && isInlineIndicator(indicator));
        indicator.setVisible(visible);
    }

    private boolean isInlineIndicator(PlayingCardIndicator indicator) {
        return indicator.getParent() instanceof HBox row
                && (row.getStyleClass().contains("playing-indicator-inline-row")
                || row.getStyleClass().contains(CHANNEL_CARD_TITLE_ACTIONS_STYLE_CLASS)
                || row.getStyleClass().contains(BOOKMARK_CARD_TITLE_TRAILING_STYLE_CLASS));
    }

    private PlayingCardIndicator findPlayingCardIndicator(Node node) {
        if (node instanceof PlayingCardIndicator indicator) {
            return indicator;
        }
        if (node instanceof Parent parent) {
            for (Node child : parent.getChildrenUnmodifiable()) {
                PlayingCardIndicator indicator = findPlayingCardIndicator(child);
                if (indicator != null) {
                    return indicator;
                }
            }
        }
        return null;
    }

    /**
     * Wires the card's hover state to the {@link HoverRevealAction} controls inside it, so the
     * "..." affordance is only built and shown on the card under the pointer rather than on every
     * card in the catalogue.
     * <p>
     * Discovery is a one-off walk when the card is configured, not something repeated per hover
     * event. Cards start concealed because a card can be recycled from the detached-card cache
     * without {@code configureCard} running again.
     */
    private void configureHoverRevealActions(Region card) {
        List<HoverRevealAction> actions = hoverRevealActionsIn(card);
        if (actions.isEmpty()) {
            return;
        }
        for (HoverRevealAction action : actions) {
            action.conceal();
        }
        card.addEventHandler(MouseEvent.MOUSE_ENTERED, event -> revealHoverActions(actions));
        card.addEventHandler(MouseEvent.MOUSE_EXITED, event -> concealHoverActions(actions));
    }

    private void revealHoverActions(List<HoverRevealAction> actions) {
        for (HoverRevealAction action : actions) {
            action.reveal();
        }
    }

    private void concealHoverActions(List<HoverRevealAction> actions) {
        for (HoverRevealAction action : actions) {
            action.conceal();
        }
    }

    private List<HoverRevealAction> hoverRevealActionsIn(Node root) {
        List<HoverRevealAction> actions = new ArrayList<>();
        collectHoverRevealActions(root, actions);
        return actions;
    }

    private void concealHoverActionsIn(Node node) {
        for (HoverRevealAction action : hoverRevealActionsIn(node)) {
            action.conceal();
        }
    }

    private void collectHoverRevealActions(Node node, List<HoverRevealAction> actions) {
        if (node == null) {
            return;
        }
        if (node instanceof HoverRevealAction action) {
            actions.add(action);
        }
        if (node instanceof javafx.scene.Parent parent) {
            for (Node child : parent.getChildrenUnmodifiable()) {
                collectHoverRevealActions(child, actions);
            }
        }
    }

    private void handleCardClicked(T item, Region card, MouseEvent event) {
        if (event.getButton() != MouseButton.PRIMARY) {
            return;
        }
        if (isInteractiveChildEvent(card, event)) {
            return;
        }
        boolean selectionHandledOnPress = Objects.equals(mousePressedSelectionItem, item);
        mousePressedSelectionItem = null;
        boolean shouldActivate = itemActivatedHandler != null
                && !isSelectionModifierDown(event)
                && event.getClickCount() == 2;
        if (shouldActivate) {
            setActivatedItem(item);
            itemActivatedHandler.accept(item);
        }
        if (!selectionHandledOnPress) {
            updateSelectionForClick(item, event);
        }
        requestGridFocusPreservingScroll();
        event.consume();
    }

    @SuppressWarnings("java:S2696")
    private void setActivatedItem(T item) {
        if (playingIndicatorEnabled) {
            ResponsiveCardGrid<?> previousGrid = activePlayingIndicatorGrid.get();
            if (previousGrid != null && previousGrid != this) {
                previousGrid.clearActivatedItem();
            }
            activePlayingIndicatorGrid = new WeakReference<>(this);
        }
        activatedItem = item;
        applyActivatedStyles(cardsByItem);
        applyActivatedStyles(detachedCardsByItem);
        refreshPlayingCardIndicators();
        // Reapply selection so the activated card keeps its ordinary selected style.
        updateSelectionStyles();
    }

    /** Marks an item as the one currently driving playback in this grid. */
    public void setActiveItem(T item) {
        if (item == null || !items.contains(item)) {
            return;
        }
        setActivatedItem(item);
    }

    private void clearActivatedItem() {
        activatedItem = null;
        applyActivatedStyles(cardsByItem);
        applyActivatedStyles(detachedCardsByItem);
        refreshPlayingCardIndicators();
        updateSelectionStyles();
    }

    /** Clear the card animation when embedded playback ends. */
    public static void clearActivePlayingIndicator() {
        ResponsiveCardGrid<?> grid = activePlayingIndicatorGrid.get();
        activePlayingIndicatorGrid = new WeakReference<>(null);
        if (grid != null) {
            grid.clearActivatedItem();
        }
    }

    private void applyActivatedStyles(Map<T, Region> cards) {
        for (Map.Entry<T, Region> entry : cards.entrySet()) {
            Region card = entry.getValue();
            boolean activated = Objects.equals(entry.getKey(), activatedItem);
            card.pseudoClassStateChanged(ACTIVATED_PSEUDO_CLASS, activated);
        }
    }

    private void refreshVisibilityObservers() {
        for (Node node : visibilityObservedNodes) {
            node.visibleProperty().removeListener(ancestorVisibilityListener);
            node.parentProperty().removeListener(ancestorParentListener);
        }
        visibilityObservedNodes.clear();

        Node node = this;
        while (node != null) {
            visibilityObservedNodes.add(node);
            node.visibleProperty().addListener(ancestorVisibilityListener);
            node.parentProperty().addListener(ancestorParentListener);
            node = node.getParent();
        }
        refreshPlayingCardIndicators();
    }

    private void refreshPlayingCardIndicators() {
        for (Map.Entry<T, Region> entry : cardsByItem.entrySet()) {
            updatePlayingCardIndicator(entry.getValue(), Objects.equals(entry.getKey(), activatedItem));
        }
        for (Region card : detachedCardsByItem.values()) {
            updatePlayingCardIndicator(card, false);
        }
    }

    private boolean isInteractiveChildEvent(Region card, MouseEvent event) {
        Object target = event.getTarget();
        while (target instanceof Node node && node != card) {
            if (node instanceof ButtonBase || node instanceof TextInputControl || node instanceof ComboBoxBase<?>) {
                return true;
            }
            target = node.getParent();
        }
        return false;
    }

    private void updateSelectionForClick(T item, MouseEvent event) {
        if (event.isShiftDown() && anchorItem != null && items.contains(anchorItem)) {
            selectRange(anchorItem, item);
        } else if (isAdditiveSelectionModifierDown(event)) {
            toggleSelection(item);
            anchorItem = item;
        } else {
            selectOnly(item);
            anchorItem = item;
        }
        focusedItem = item;
        rememberFocusedIndex(item);
        updateSelectionStyles();
    }

    private boolean isSelectionModifierDown(MouseEvent event) {
        return event != null && (event.isShiftDown() || isAdditiveSelectionModifierDown(event));
    }

    private boolean isAdditiveSelectionModifierDown(MouseEvent event) {
        return event != null && (event.isShortcutDown() || event.isControlDown() || event.isMetaDown());
    }

    private boolean isAdditiveSelectionModifierDown(KeyEvent event) {
        return event != null && (event.isShortcutDown() || event.isControlDown() || event.isMetaDown());
    }

    private void handleGridTabTraversalKeyPressed(KeyEvent event) {
        if (event == null || event.getCode() != KeyCode.TAB || items.isEmpty() || getScene() == null) {
            return;
        }
        Node focusOwner = getScene().getFocusOwner();
        T ownerItem = itemForNode(focusOwner);
        if (ownerItem != null && focusableDescendantWithinCard(focusOwner, cardsByItem.get(ownerItem)) != null) {
            if (event.isShiftDown()) {
                focusItem(ownerItem);
                event.consume();
                return;
            }
            int ownerIndex = items.indexOf(ownerItem);
            if (ownerIndex >= 0 && ownerIndex < items.size() - 1) {
                focusItem(items.get(ownerIndex + 1));
                event.consume();
            }
            return;
        }
        if (focusOwner != this) {
            return;
        }
        int currentIndex = currentKeyboardIndex();
        if (event.isShiftDown()) {
            if (currentIndex > 0 && focusInteractiveChild(items.get(currentIndex - 1), true)) {
                event.consume();
            }
            return;
        }
        T currentItem = items.get(Math.clamp(currentIndex, 0, items.size() - 1));
        if (focusInteractiveChild(currentItem, false)) {
            event.consume();
        }
    }

    private void registerInteractiveChildFocusListeners(T item, Region card) {
        for (Node child : focusableDescendants(card)) {
            child.focusedProperty().addListener((_, _, focused) -> {
                if (Boolean.TRUE.equals(focused) && !mouseSelectionInProgress && !suppressFocusSelection) {
                    focusSelectionFromFocusEvent(item);
                }
            });
        }
    }

    private boolean focusInteractiveChild(T item, boolean last) {
        Region card = cardsByItem.get(item);
        if (card == null) {
            return false;
        }
        List<Node> descendants = focusableDescendants(card);
        if (descendants.isEmpty()) {
            return false;
        }
        Node target = last ? descendants.getLast() : descendants.getFirst();
        focusSelection(item);
        scrollIntoPageView(card);
        target.requestFocus();
        return true;
    }

    private Node focusableDescendantWithinCard(Node node, Region card) {
        if (node == null || card == null) {
            return null;
        }
        Node current = node;
        while (current != null && current != card) {
            if (isFocusableDescendant(current)) {
                return current;
            }
            current = current.getParent();
        }
        return null;
    }

    private T itemForNode(Node node) {
        if (node == null) {
            return null;
        }
        for (Map.Entry<T, Region> entry : cardsByItem.entrySet()) {
            if (entry.getValue() == node || isDescendantOf(node, entry.getValue())) {
                return entry.getKey();
            }
        }
        return null;
    }

    private List<Node> focusableDescendants(Node root) {
        List<Node> descendants = new ArrayList<>();
        collectFocusableDescendants(root, descendants);
        return descendants;
    }

    private void collectFocusableDescendants(Node node, List<Node> descendants) {
        if (node == null) {
            return;
        }
        if (isFocusableDescendant(node)) {
            descendants.add(node);
        }
        if (node instanceof javafx.scene.Parent parent) {
            for (Node child : parent.getChildrenUnmodifiable()) {
                collectFocusableDescendants(child, descendants);
            }
        }
    }

    private boolean isFocusableDescendant(Node node) {
        return node != null
                && node != this
                && node.isFocusTraversable()
                && node.isVisible()
                && !node.isDisabled();
    }

    private void normalizeContextSelection(T item) {
        if (!selectedItems.contains(item)) {
            selectOnly(item);
        }
        focusedItem = item;
        rememberFocusedIndex(item);
        anchorItem = item;
        updateSelectionStyles();
    }

    private void toggleSelection(T item) {
        if (selectedItems.contains(item)) {
            selectedItemsInternal.remove(item);
        } else {
selectedItemsInternal.add(item);
        }
    }

    private void selectRange(T fromItem, T toItem) {
        int from = items.indexOf(fromItem);
        int to = items.indexOf(toItem);
        if (from < 0 || to < 0) {
            selectOnly(toItem);
            return;
        }
        int start = Math.min(from, to);
        int end = Math.max(from, to);
        selectedItemsInternal.setAll(items.subList(start, end + 1));
    }

    private void showContextMenu(T item, Region card, ContextMenuEvent event) {
        normalizeContextSelection(item);
        if (contextMenuFactory == null) {
            return;
        }
        ContextMenu menu = contextMenuFactory.create(item, List.copyOf(selectedItems), card);
        if (menu == null) {
            return;
        }
        UiI18n.preparePopupControl(menu, card);
        menu.show(card, event.getScreenX(), event.getScreenY());
        event.consume();
    }

    private void configureDragHandlers(T item, Region card) {
        card.setOnDragDetected(event -> {
            int sourceIndex = items.indexOf(item);
            if (sourceIndex < 0) {
                return;
            }
            normalizeContextSelection(item);
            Dragboard dragboard = card.startDragAndDrop(TransferMode.MOVE);
            dragboard.setDragView(card.snapshot(new SnapshotParameters(), null));
            ClipboardContent content = new ClipboardContent();
            content.put(CARD_INDEX_FORMAT, sourceIndex);
            dragboard.setContent(content);
            event.consume();
        });
        card.setOnDragOver(event -> {
            Dragboard dragboard = event.getDragboard();
            if (dragboard.hasContent(CARD_INDEX_FORMAT) && items.indexOf(item) != (Integer) dragboard.getContent(CARD_INDEX_FORMAT)) {
                event.acceptTransferModes(TransferMode.MOVE);
                event.consume();
            }
        });
        card.setOnDragDropped(event -> {
            Dragboard dragboard = event.getDragboard();
            if (!dragboard.hasContent(CARD_INDEX_FORMAT)) {
                event.setDropCompleted(false);
                return;
            }
            int sourceIndex = (Integer) dragboard.getContent(CARD_INDEX_FORMAT);
            int targetIndex = items.indexOf(item);
            boolean completed = moveItem(sourceIndex, targetIndex);
            event.setDropCompleted(completed);
            event.consume();
        });
    }

    private boolean moveItem(int sourceIndex, int targetIndex) {
        if (sourceIndex < 0 || sourceIndex >= items.size() || targetIndex < 0 || targetIndex >= items.size() || sourceIndex == targetIndex) {
            return false;
        }
        T moved = items.remove(sourceIndex);
        int adjustedTarget = targetIndex;
        if (adjustedTarget > items.size()) {
            adjustedTarget = items.size();
        }
        items.add(adjustedTarget, moved);
        focusedItem = moved;
        rememberFocusedIndex(moved);
        selectOnly(moved);
        anchorItem = moved;
        if (itemsReorderedHandler != null) {
            itemsReorderedHandler.accept(List.copyOf(items));
        }
        return true;
    }

    private void handleNavigationKeyPressed(KeyEvent event) {
        if (items.isEmpty()) {
            return;
        }
        if (event.getCode() == KeyCode.A && isAdditiveSelectionModifierDown(event)) {
            selectItems(items);
            event.consume();
            return;
        }
        KeyCode keyCode = event.getCode();
        int currentIndex = currentKeyboardIndex();
        int targetIndex = switch (keyCode) {
            case LEFT -> Math.max(0, currentIndex - 1);
            case RIGHT -> Math.min(items.size() - 1, currentIndex + 1);
            case UP -> Math.max(0, currentIndex - columnCount);
            case DOWN -> Math.min(items.size() - 1, currentIndex + columnCount);
            case HOME -> 0;
            case END -> items.size() - 1;
            default -> currentIndex;
        };
        if (targetIndex == currentIndex && isNavigationKey(keyCode)) {
            event.consume();
            return;
        }
        if (targetIndex != currentIndex) {
            T target = items.get(targetIndex);
            if (event.isShiftDown() && anchorItem != null && items.contains(anchorItem)) {
                selectRange(anchorItem, target);
                focusedItem = target;
                rememberFocusedIndex(target);
                updateSelectionStyles();
                requestFocusForItemPreservingSelection(target);
            } else if (isAdditiveSelectionModifierDown(event)) {
                focusedItem = target;
                rememberFocusedIndex(target);
                requestFocusForItemPreservingSelection(target);
            } else {
                focusItem(target);
            }
            event.consume();
        }
    }

    private boolean isNavigationKey(KeyCode keyCode) {
        return keyCode == KeyCode.LEFT
                || keyCode == KeyCode.RIGHT
                || keyCode == KeyCode.UP
                || keyCode == KeyCode.DOWN
                || keyCode == KeyCode.HOME
                || keyCode == KeyCode.END;
    }

    private int currentKeyboardIndex() {
        T current = getFocusedItem();
        int currentIndex = current == null ? -1 : items.indexOf(current);
        if (currentIndex >= 0) {
            return currentIndex;
        }
        return selectedItems.isEmpty() ? 0 : Math.max(0, items.indexOf(selectedItems.getFirst()));
    }

    private void ensureInitialSelection() {
        if (items.isEmpty()) {
            focusedItem = null;
            anchorItem = null;
            focusedItemIndex = -1;
            updateSelectionStyles();
            return;
        }
        if (focusedItem != null && items.contains(focusedItem)) {
            rememberFocusedIndex(focusedItem);
            return;
        }
        if (!selectedItems.isEmpty()) {
            focusedItem = selectedItems.getFirst();
            rememberFocusedIndex(focusedItem);
            anchorItem = focusedItem;
            updateSelectionStyles();
            return;
        }
        focusedItem = itemAtRememberedIndex();
        anchorItem = focusedItem;
        selectOnly(focusedItem);
        updateSelectionStyles();
    }

    private void scheduleInitialItemFocus() {
        if (items.isEmpty()) {
            return;
        }
        T target = getFocusedItem();
        if (target == null) {
            return;
        }
        Platform.runLater(() -> focusSelectedItemIfAppropriate(target));
    }

    private void focusSelectedItemIfAppropriate(T item) {
        if (item == null || !isDisplayable() || !items.contains(item)) {
            return;
        }
        if (!Objects.equals(item, getFocusedItem())) {
            return;
        }
        Node focusOwner = getScene().getFocusOwner();
        if (focusOwner instanceof TextInputControl || isDescendantOf(focusOwner, this)) {
            return;
        }
        Region card = cardsByItem.get(item);
        if (card != null) {
            requestGridFocusPreservingScroll();
        }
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

    private void updateCardWidths() {
        double available = getWidth();
        Insets padding = cardPane.getPadding();
        available = Math.max(0, available - padding.getLeft() - padding.getRight() - 2);
        if (available <= 0) {
            // The grid has not been sized yet (first layout pass, or detached). Cards must never
            // be left at their factory width in that window: a GridPane sizes each column to its
            // widest member, so a card with an unbounded max width is sized by its content. For
            // account cards that means a pinned card (which carries an extra 24px pin wrapper)
            // widens its column, every other card in it shifts, and the overflow spills into the
            // pane on the right. Clamp to the configured minimum so a card is always exactly one
            // column wide and can never overlap a neighbour.
            columnCount = 1;
            computedCardWidth = minCardWidth;
            for (Region card : cardsByItem.values()) {
                applyComputedCardWidth(card);
            }
            if (virtualizedActive) {
                updateVirtualContentHeight();
                scheduleVirtualWindowUpdate();
            }
            return;
        }

        int previousColumnCount = columnCount;
        double previousCardWidth = computedCardWidth;
        if (singleColumn) {
            columnCount = 1;
            computedCardWidth = available;
            for (Region card : cardsByItem.values()) {
                applyComputedCardWidth(card);
            }
            updateVirtualLayoutAfterWidthChange(previousColumnCount, previousCardWidth);
            if (previousColumnCount != columnCount) {
                repositionCards();
            }
            return;
        }

        int columns = Math.max(1, (int) Math.floor((available + horizontalGap) / (minCardWidth + horizontalGap)));
        double cardWidth = calculateCardWidth(available, columns);
        while (cardWidth > maxCardWidth && calculateCardWidth(available, columns + 1) >= minCardWidth) {
            columns++;
            cardWidth = calculateCardWidth(available, columns);
        }
        columnCount = Math.max(1, columns);
        computedCardWidth = cardWidth;
        for (Region card : cardsByItem.values()) {
            applyComputedCardWidth(card);
        }
        updateVirtualLayoutAfterWidthChange(previousColumnCount, previousCardWidth);
        if (previousColumnCount != columnCount) {
            repositionCards();
        }
    }

    private void repositionCards() {
        if (virtualizedActive || cardsByItem.isEmpty()) {
            return;
        }
        int gridCol = 0;
        int gridRow = 0;
        for (T item : items) {
            Region card = cardsByItem.get(item);
            if (card == null) {
                continue;
            }
            GridPane.setColumnIndex(card, gridCol);
            GridPane.setRowIndex(card, gridRow);
            gridCol++;
            if (gridCol >= columnCount) {
                gridCol = 0;
                gridRow++;
            }
        }
    }

    private double requiredCardMinHeight(Region card, double minimum) {
        double contentHeight = Math.ceil(card.prefHeight(computedCardWidth));
        double required = Math.max(minimum, contentHeight);
        return epgCardSizingEnabled && card.getStyleClass().contains("epg-summary-card")
                ? Math.ceil(required * 1.1) : required;
    }

    private void applyComputedCardWidth(Region card) {
        if (card == null) {
            return;
        }
        card.setMinWidth(computedCardWidth);
        card.setPrefWidth(computedCardWidth);
        card.setMaxWidth(computedCardWidth);
        if (virtualizedActive) {
            double requiredBaseHeight = requiredCardMinHeight(card, cardMinHeight);
            card.setMinHeight(Math.max(requiredBaseHeight, virtualCardHeight()));
            if (requiredBaseHeight > virtualCardHeight() + 1) {
                requestCardHeightMeasurement();
            }
        }
    }

    private void updateVirtualLayoutAfterWidthChange(int previousColumnCount, double previousCardWidth) {
        // Opening the wide player reflows both bookmark and channel grids. Anchor to
        // the activated card after layout rather than retaining the old scroll fraction.
        if (previousColumnCount > 1 && columnCount == 1 && activatedItem != null) {
            scrollItemIntoViewAfterLayout(activatedItem, 2);
        }
        if (!virtualizedActive) {
            return;
        }
        updateVirtualContentHeight();
        if (previousColumnCount != columnCount || Math.abs(previousCardWidth - computedCardWidth) >= 0.5) {
            firstRenderedIndex = -1;
            requestCardHeightMeasurement();
        }
        scheduleVirtualWindowUpdate();
    }

    private void focusItem(T item) {
        focusSelection(item);
        requestFocusForItem(item);
    }

    private void requestFocusForItem(T item) {
        requestFocusForItem(item, false);
    }

    private void requestFocusForItemPreservingSelection(T item) {
        requestFocusForItem(item, true);
    }

    private void requestFocusForItem(T item, boolean preserveSelection) {
        if (virtualizedActive) {
            int itemIndex = items.indexOf(item);
            scrollItemIndexIntoEstimatedView(itemIndex);
            updateVirtualWindow();
        }
        Region card = cardsByItem.get(item);
        if (card != null) {
            boolean previousSuppressFocusSelection = suppressFocusSelection;
            suppressFocusSelection = suppressFocusSelection || preserveSelection;
            try {
                if (isCardVisibleInPageView(card)) {
                    requestGridFocusPreservingScroll();
                } else {
                    requestGridFocusPreservingScroll(() -> scrollIntoPageView(card));
                }
            } finally {
                suppressFocusSelection = previousSuppressFocusSelection;
            }
        } else {
            requestGridFocus();
        }
    }

    private void requestGridFocus() {
        if (isDisplayable()) {
            requestFocus();
        }
    }

    private void requestGridFocusPreservingScroll() {
        requestGridFocusPreservingScroll(null);
    }

    private void requestGridFocusPreservingScroll(Runnable afterRestore) {
        if (!isDisplayable()) {
            return;
        }
        ScrollPane scrollPane = findAncestorScrollPane();
        if (scrollPane == null) {
            requestGridFocus();
            if (afterRestore != null) {
                Platform.runLater(afterRestore);
            }
            return;
        }
        double originalHValue = scrollPane.getHvalue();
        double originalVValue = scrollPane.getVvalue();
        int restoreGeneration = nextScrollRestoreGeneration();
        requestFocus();
        Platform.runLater(() -> {
            restoreScrollPosition(scrollPane, originalHValue, originalVValue, restoreGeneration);
            if (afterRestore != null) {
                afterRestore.run();
                return;
            }
            restoreScrollPositionAfterPulses(scrollPane, originalHValue, originalVValue, restoreGeneration, 3);
        });
    }

    private int nextScrollRestoreGeneration() {
        return ++scrollRestoreGeneration;
    }

    private void restoreScrollPositionAfterPulses(
            ScrollPane scrollPane,
            double hValue,
            double vValue,
            int restoreGeneration,
            int remainingPasses
    ) {
        if (remainingPasses <= 0 || restoreGeneration != scrollRestoreGeneration) {
            return;
        }
        Platform.runLater(() -> {
            restoreScrollPosition(scrollPane, hValue, vValue, restoreGeneration);
            restoreScrollPositionAfterPulses(scrollPane, hValue, vValue, restoreGeneration, remainingPasses - 1);
        });
    }

    private void restoreScrollPosition(ScrollPane scrollPane, double hValue, double vValue, int restoreGeneration) {
        if (restoreGeneration != scrollRestoreGeneration) {
            return;
        }
        restoreScrollPosition(scrollPane, hValue, vValue);
    }

    private void restoreScrollPosition(ScrollPane scrollPane, double hValue, double vValue) {
        if (scrollPane == null || scrollPane.getScene() == null) {
            return;
        }
        scrollPane.setHvalue(hValue);
        scrollPane.setVvalue(vValue);
    }

    private void focusSelection(T item) {
        selectOnly(item);
        focusedItem = item;
        rememberFocusedIndex(item);
        anchorItem = item;
        updateSelectionStyles();
    }

    private void focusSelectionFromFocusEvent(T item) {
        if (selectedItems.contains(item)) {
            focusedItem = item;
            rememberFocusedIndex(item);
            if (anchorItem == null || !items.contains(anchorItem)) {
                anchorItem = item;
            }
            updateSelectionStyles();
            return;
        }
        focusSelection(item);
    }

    private void scrollIntoPageView(Region card) {
        ScrollPane pageScrollPane = findAncestorScrollPane();
        if (pageScrollPane == null || pageScrollPane.getContent() == null) {
            return;
        }
        double viewportHeight = pageScrollPane.getViewportBounds().getHeight();
        double contentHeight = pageScrollPane.getContent().getLayoutBounds().getHeight();
        if (viewportHeight <= 0 || contentHeight <= viewportHeight) {
            return;
        }
        Bounds cardBounds = cardBoundsInScrollContent(card, pageScrollPane);
        if (cardBounds == null) {
            return;
        }
        double scrollableHeight = contentHeight - viewportHeight;
        double currentPixels = pageScrollPane.getVvalue() * scrollableHeight;
        double cardTop = cardBounds.getMinY();
        double cardBottom = cardBounds.getMaxY();
        double viewportTop = currentPixels;
        double viewportBottom = currentPixels + viewportHeight;
        if (isVerticallyVisible(cardTop, cardBottom, viewportTop, viewportBottom)) {
            return;
        }
        double nextPixels = currentPixels;
        if (cardTop < viewportTop) {
            nextPixels = Math.max(0, cardTop - verticalGap);
        } else if (cardBottom > viewportBottom) {
            nextPixels = Math.min(scrollableHeight, cardBottom - viewportHeight + verticalGap);
        }
        double nextValue = Math.clamp(nextPixels / scrollableHeight, 0, 1);
        // A tiny scroll fraction can still hide an entire card in a large catalogue.
        if (Math.abs(nextPixels - currentPixels) >= 1) {
            pageScrollPane.setVvalue(nextValue);
        }
    }

    private boolean isCardVisibleInPageView(Region card) {
        ScrollPane pageScrollPane = findAncestorScrollPane();
        if (card == null || pageScrollPane == null || pageScrollPane.getContent() == null) {
            return false;
        }
        double viewportHeight = pageScrollPane.getViewportBounds().getHeight();
        double contentHeight = pageScrollPane.getContent().getLayoutBounds().getHeight();
        if (viewportHeight <= 0 || contentHeight <= viewportHeight) {
            return true;
        }
        Bounds cardBounds = cardBoundsInScrollContent(card, pageScrollPane);
        if (cardBounds == null) {
            return false;
        }
        double scrollableHeight = contentHeight - viewportHeight;
        double viewportTop = pageScrollPane.getVvalue() * scrollableHeight;
        double viewportBottom = viewportTop + viewportHeight;
        return isVerticallyVisible(cardBounds.getMinY(), cardBounds.getMaxY(), viewportTop, viewportBottom);
    }

    private boolean isVerticallyVisible(double cardTop, double cardBottom, double viewportTop, double viewportBottom) {
        return cardTop >= viewportTop - SCROLL_VISIBILITY_TOLERANCE
                && cardBottom <= viewportBottom + SCROLL_VISIBILITY_TOLERANCE;
    }

    private Bounds cardBoundsInScrollContent(Region card, ScrollPane scrollPane) {
        if (card == null || scrollPane == null || scrollPane.getContent() == null) {
            return null;
        }
        return localBoundsInAncestor(card, scrollPane.getContent(), card.getBoundsInLocal());
    }

    private Bounds localBoundsInAncestor(Node node, Node ancestor, Bounds bounds) {
        Bounds currentBounds = bounds;
        Node current = node;
        while (current != null && current != ancestor) {
            currentBounds = current.localToParent(currentBounds);
            current = current.getParent();
        }
        return current == ancestor ? currentBounds : null;
    }

    private void scrollItemIntoViewAfterLayout(T item, int remainingPasses) {
        Platform.runLater(() -> {
            if (getScene() != null) {
                requestLayout();
                ScrollPane scrollPane = findAncestorScrollPane();
                if (scrollPane != null) scrollPane.requestLayout();
                getScene().getRoot().applyCss();
                getScene().getRoot().layout();
            }
            nextScrollRestoreGeneration();
            scrollItemIntoView(item);
            if (remainingPasses > 0) {
                scrollItemIntoViewAfterLayout(item, remainingPasses - 1);
            }
        });
    }

    private void scrollItemIntoView(T item) {
        if (item == null || !items.contains(item) || !isDisplayable()) {
            return;
        }
        if (virtualizedActive) {
            int itemIndex = items.indexOf(item);
            scrollItemIndexIntoEstimatedView(itemIndex);
            updateVirtualWindow();
            cardPane.applyCss();
            cardPane.layout();
        }
        Region card = cardsByItem.get(item);
        if (card != null) {
            scrollIntoPageView(card);
        }
    }

    private ScrollPane findAncestorScrollPane() {
        Node node = getParent();
        while (node != null) {
            if (node instanceof ScrollPane scrollPane) {
                return scrollPane;
            }
            node = node.getParent();
        }
        return null;
    }

    private double calculateCardWidth(double available, int columns) {
        return Math.floor((available - (horizontalGap * (columns - 1))) / columns);
    }

    private void pruneSelection() {
        selectedItemsInternal.removeIf(item -> !items.contains(item));
        if (focusedItem != null && !items.contains(focusedItem)) {
            if (selectedItems.isEmpty()) {
                focusedItem = null;
            } else {
                focusedItem = selectedItems.getFirst();
                rememberFocusedIndex(focusedItem);
            }
        }
        if (anchorItem != null && !items.contains(anchorItem)) {
            anchorItem = focusedItem;
        }
    }

    private void updateSelectionStyles() {
        for (Map.Entry<T, Region> entry : cardsByItem.entrySet()) {
            T item = entry.getKey();
            boolean selected = selectedItems.contains(item);
            Region card = entry.getValue();
            card.pseudoClassStateChanged(SELECTED_PSEUDO_CLASS, selected);
            if (selected && !card.getStyleClass().contains(SELECTED_STYLE_CLASS)) {
                card.getStyleClass().add(SELECTED_STYLE_CLASS);
            } else if (!selected) {
                card.getStyleClass().remove(SELECTED_STYLE_CLASS);
            }
        }
    }

    private void selectOnly(T item) {
        selectedItemsInternal.clear();
        selectedItemsInternal.add(item);
    }

    private void rememberFocusedIndex(T item) {
        focusedItemIndex = item == null ? -1 : items.indexOf(item);
    }

    private T itemAtRememberedIndex() {
        if (focusedItemIndex >= 0 && focusedItemIndex < items.size()) {
            return items.get(focusedItemIndex);
        }
        return items.getFirst();
    }

    private void updatePlaceholderVisibility() {
        boolean showPlaceholder = items.isEmpty() && !placeholder.getChildren().isEmpty();
        placeholder.setVisible(showPlaceholder);
        placeholder.setManaged(showPlaceholder);
    }
}
