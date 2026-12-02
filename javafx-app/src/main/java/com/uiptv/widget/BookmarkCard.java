package com.uiptv.widget;

import com.uiptv.util.I18n;
import javafx.geometry.Pos;
import javafx.scene.Node;
import javafx.scene.control.Label;
import javafx.scene.layout.HBox;
import javafx.scene.layout.Priority;
import javafx.scene.layout.Region;
import javafx.scene.layout.StackPane;
import javafx.scene.layout.VBox;
import javafx.scene.text.Text;
import javafx.scene.text.TextFlow;

public class BookmarkCard extends HBox {
    private static final String BOOKMARK_CARD_TITLE_TRAILING_STYLE_CLASS = "bookmark-card-title-trailing";
    private static final String CHANNEL_CARD_TITLE_ACTIONS_STYLE_CLASS = "channel-card-title-actions";
    private final AsyncImageView imageView = new AsyncImageView();
    private final Label subtitleLabel = new Label();
    private final Label drmBadge = new Label(I18n.tr("autoDrm"));

    @SuppressWarnings("java:S107")
    public BookmarkCard(String title,
                        String subtitle,
                        String logoUrl,
                        boolean loadImage,
                        String imageCacheName,
                        boolean drmProtected) {
        this(title, subtitle, logoUrl, loadImage, imageCacheName, drmProtected, null);
    }

    public BookmarkCard(String title,
                        String subtitle,
                        String logoUrl,
                        boolean loadImage,
                        String imageCacheName,
                        boolean drmProtected,
                        Node trailingAction) {
        this(title, "", subtitle, logoUrl, loadImage, imageCacheName, drmProtected, trailingAction);
    }

    @SuppressWarnings("java:S107")
    public BookmarkCard(String title,
                        String titleSuffix,
                        String subtitle,
                        String logoUrl,
                        boolean loadImage,
                        String imageCacheName,
                        boolean drmProtected,
                        Node trailingAction) {
        getStyleClass().add("bookmark-card");
        UiRenderQuality.optimizeLayout(this);
        UiRenderQuality.optimizeTextNode(subtitleLabel);
        UiRenderQuality.optimizeTextNode(drmBadge);
        setAlignment(Pos.CENTER_LEFT);
        setSpacing(10);
        setMinHeight(104);
        setMaxHeight(Region.USE_PREF_SIZE);
        boolean showDrmBadgeOnImage = loadImage && drmProtected;

        subtitleLabel.getStyleClass().add("bookmark-channel-account");
        subtitleLabel.setMinWidth(0);
        subtitleLabel.setMaxWidth(Double.MAX_VALUE);
        subtitleLabel.setWrapText(false);
        subtitleLabel.setTextOverrun(javafx.scene.control.OverrunStyle.ELLIPSIS);
        subtitleLabel.setTooltip(new javafx.scene.control.Tooltip(subtitle == null ? "" : subtitle));
        String safeSubtitle = subtitle == null ? "" : subtitle;
        subtitleLabel.setText(safeSubtitle);
        subtitleLabel.setVisible(!safeSubtitle.isBlank());
        subtitleLabel.setManaged(!safeSubtitle.isBlank());

        drmBadge.getStyleClass().add("drm-badge");
        drmBadge.setVisible(drmProtected);
        drmBadge.setManaged(drmProtected);
        drmBadge.setMinWidth(Region.USE_PREF_SIZE);
        drmBadge.setMaxWidth(Region.USE_PREF_SIZE);
        drmBadge.setMouseTransparent(true);
        if (showDrmBadgeOnImage) {
            drmBadge.getStyleClass().add("drm-badge-overlay");
            StackPane.setAlignment(drmBadge, Pos.BOTTOM_RIGHT);
        }

        TextFlow titleFlow = createTitleFlow(title, titleSuffix);
        HBox titleRow = new HBox(6, titleFlow);
        titleRow.getStyleClass().add("playing-indicator-inline-row");
        UiRenderQuality.optimizeLayout(titleRow);
        titleRow.setAlignment(Pos.CENTER_LEFT);
        titleRow.setFillHeight(false);
        titleRow.setMinWidth(0);
        titleRow.setMaxWidth(Double.MAX_VALUE);

        HBox titleTrailing = createTitleTrailing(drmProtected && !showDrmBadgeOnImage, trailingAction);
        Region titleRowSpacer = new Region();
        HBox.setHgrow(titleRowSpacer, Priority.ALWAYS);
        titleRow.getChildren().add(titleRowSpacer);
        if (titleTrailing != null) {
            titleRow.getChildren().add(titleTrailing);
        }

        VBox text = new VBox(4, titleRow, subtitleLabel);
        UiRenderQuality.optimizeLayout(text);
        text.setAlignment(Pos.CENTER_LEFT);
        text.setMinWidth(0);
        text.setMaxWidth(Double.MAX_VALUE);
        HBox.setHgrow(text, Priority.ALWAYS);

        if (!loadImage) {
            getChildren().add(text);
            return;
        }

        imageView.loadImage(logoUrl, imageCacheName, title);
        if (showDrmBadgeOnImage) {
            imageView.getChildren().add(drmBadge);
        }
        getChildren().addAll(imageView, text);
    }

    private TextFlow createTitleFlow(String title, String titleSuffix) {
        String safeTitle = title == null ? "" : title;
        String safeSuffix = titleSuffix == null ? "" : titleSuffix;
        Text titleText = new Text(safeTitle);
        titleText.getStyleClass().add("bookmark-channel-title-text");
        UiRenderQuality.optimizeTextNode(titleText);

        TextFlow titleFlow = new TextFlow(titleText);
        titleFlow.getStyleClass().add("bookmark-title-flow");
        titleFlow.setMinWidth(0);
        titleFlow.setMaxWidth(Double.MAX_VALUE);
        titleFlow.setLineSpacing(1.5);
        UiRenderQuality.optimizeLayout(titleFlow);

        if (!safeSuffix.isBlank()) {
            Text suffixText = new Text(safeTitle.isBlank() ? safeSuffix : " " + safeSuffix);
            suffixText.getStyleClass().add("bookmark-account-suffix-text");
            UiRenderQuality.optimizeTextNode(suffixText);
            titleFlow.getChildren().add(suffixText);
        }
        return titleFlow;
    }

    private HBox createTitleTrailing(boolean drmProtected, Node trailingAction) {
        if (!drmProtected && trailingAction == null) {
            return null;
        }
        HBox trailing = new HBox(6);
        trailing.getStyleClass().add(BOOKMARK_CARD_TITLE_TRAILING_STYLE_CLASS);
        UiRenderQuality.optimizeLayout(trailing);
        // The title row is taller than the 24px action cells once programme details are attached.
        // Keep every trailing affordance on the same top edge; centering the trailing HBox makes
        // the bookmark visibly lower than the recording/menu icons in the selected card.
        trailing.setAlignment(Pos.TOP_RIGHT);
        trailing.setMinWidth(Region.USE_PREF_SIZE);
        trailing.setMaxWidth(Region.USE_PREF_SIZE);

        if (drmProtected) {
            trailing.getChildren().add(drmBadge);
        }
        if (trailingAction != null) {
            trailingAction.getStyleClass().add("bookmark-card-title-action");
            if (!trailingAction.getStyleClass().contains(CHANNEL_CARD_TITLE_ACTIONS_STYLE_CLASS)) {
                pinToPreferredWidth(trailingAction);
            }
            trailing.getChildren().add(trailingAction);
        }
        return trailing;
    }

    private void pinToPreferredWidth(Node node) {
        if (node instanceof Region region) {
            region.setMinWidth(Region.USE_PREF_SIZE);
            region.setMaxWidth(Region.USE_PREF_SIZE);
        }
    }

    public void dispose() {
        imageView.clearImage();
    }
}
