package com.uiptv.widget;

import com.uiptv.ui.util.ImageCacheManager;
import javafx.application.Platform;
import javafx.scene.control.Label;
import javafx.geometry.Pos;
import javafx.scene.image.Image;
import javafx.scene.image.ImageView;
import javafx.scene.layout.StackPane;
import javafx.scene.shape.Rectangle;

import java.util.Locale;
import java.util.Objects;
import java.util.concurrent.ConcurrentLinkedQueue;
import java.util.concurrent.atomic.AtomicReference;

public class AsyncImageView extends StackPane {
    private static final int IMAGE_VIEW_WIDTH = 48;
    private static final int IMAGE_VIEW_HEIGHT = 48;
    private static final double IMAGE_PADDING = 6.0;
    public static final String IMAGE_VIEW_STYLE_CSS = "channel-logo-view";
    public static final String HAS_IMAGE_STYLE_CSS = "has-image";
    private static final String HAS_FALLBACK_INITIALS_STYLE_CSS = "has-fallback-initials";

    private final ImageView imageView = new ImageView();
    private final Label fallbackInitials = new Label("TV");
    @SuppressWarnings("java:S1450")
    private volatile String currentUrl;
    private String primaryUrl;
    private String primaryType;
    private volatile String fallbackUrl;
    private volatile String fallbackType;
    private volatile boolean primaryFailed;
    private javafx.animation.PauseTransition loadDebounce;
    private static volatile boolean scrolling = false;
    private static final ConcurrentLinkedQueue<AsyncImageView> PENDING_UI_UPDATES = new ConcurrentLinkedQueue<>();
    private static volatile boolean uiUpdateScheduled = false;
    private static final Object UI_UPDATE_LOCK = new Object();
    private final AtomicReference<javafx.scene.image.Image> pendingImage = new AtomicReference<>();
    private volatile String pendingUrl;

    public static void setScrolling(boolean active) {
        scrolling = active;
    }

    private static long scrollDebounceMillis() {
        return scrolling ? 400 : 300;
    }

    public AsyncImageView() {
        getStyleClass().add(IMAGE_VIEW_STYLE_CSS);
        setAlignment(Pos.CENTER);
        setPrefSize(IMAGE_VIEW_WIDTH, IMAGE_VIEW_HEIGHT);
        setMinSize(IMAGE_VIEW_WIDTH, IMAGE_VIEW_HEIGHT);
        setMaxSize(IMAGE_VIEW_WIDTH, IMAGE_VIEW_HEIGHT);
        getStyleClass().add(HAS_FALLBACK_INITIALS_STYLE_CSS);

        imageView.setFitWidth(IMAGE_VIEW_WIDTH - IMAGE_PADDING);
        imageView.setFitHeight(IMAGE_VIEW_HEIGHT - IMAGE_PADDING);
        imageView.setPreserveRatio(true);
        imageView.setVisible(false);

        fallbackInitials.getStyleClass().add("channel-logo-initials");
        fallbackInitials.setMaxSize(IMAGE_VIEW_WIDTH, IMAGE_VIEW_HEIGHT);
        fallbackInitials.setMinSize(IMAGE_VIEW_WIDTH, IMAGE_VIEW_HEIGHT);
        fallbackInitials.setPrefSize(IMAGE_VIEW_WIDTH, IMAGE_VIEW_HEIGHT);
        fallbackInitials.setMouseTransparent(true);
        fallbackInitials.setTextOverrun(javafx.scene.control.OverrunStyle.CLIP);
        Rectangle initialsClip = new Rectangle(IMAGE_VIEW_WIDTH, IMAGE_VIEW_HEIGHT);
        initialsClip.setArcWidth(24);
        initialsClip.setArcHeight(24);
        fallbackInitials.setClip(initialsClip);

        getChildren().addAll(fallbackInitials, imageView);
    }

    public void loadImage(String url,String type) {
        loadImage(url, type, "");
    }

    public void loadImage(String url, String type, String label) {
        String initials = channelLogoInitials(label);
        fallbackInitials.setText(initials);
        fallbackInitials.setVisible(true);
        primaryUrl=url; primaryType=type; primaryFailed=false; fallbackUrl=null; fallbackType=null;
        loadImageUrl(url,type);
    }

    static String channelLogoInitials(String label) {
        if (label == null || label.isBlank()) return "TV";
        String clean = label.replaceAll("[^\\p{L}\\s]+", " ").trim();
        if (clean.isEmpty()) return "TV";
        String[] words = clean.split("\\s+");
        if (words.length >= 2) {
            return new String(Character.toChars(words[0].codePointAt(0))).toUpperCase(Locale.ROOT)
                    + new String(Character.toChars(words[1].codePointAt(0))).toUpperCase(Locale.ROOT);
        }
        int[] codePoints = words[0].codePoints().limit(2).toArray();
        return new String(codePoints, 0, codePoints.length).toUpperCase(Locale.ROOT);
    }

    /** Optional EPG artwork, supplied only for enabled live cards; primary images always win. */
    public void setFallbackImage(String url,String type) {
        String previous=fallbackUrl;
        fallbackUrl=url==null ? "" : url; fallbackType=type;
        if(fallbackUrl.isBlank()) {
            if(previous!=null && !previous.isBlank() && Objects.equals(currentUrl,previous)) loadImageUrl(primaryUrl,primaryType);
        } else if(currentUrl==null || currentUrl.isBlank() || primaryFailed || Objects.equals(currentUrl,previous)) {
            loadImageUrl(fallbackUrl,type);
        }
    }

    private void loadImageUrl(String url,String type) {
        if (url == null || url.isEmpty()) {
            clearImageState();
            return;
        }
        if (Objects.equals(url, this.currentUrl) && imageView.getImage() != null) {
            return;
        }

        this.currentUrl = url;

        String cacheKey = type.toLowerCase(Locale.ROOT) + ":" + ImageCacheManager.normalizeLoadUrl(url);
        Image cached = ImageCacheManager.getCachedImage(cacheKey);
        if (cached != null) {
            applyImage(cached);
            return;
        }

        if (loadDebounce == null) {
            loadDebounce = new javafx.animation.PauseTransition(javafx.util.Duration.millis(scrollDebounceMillis() * 1.0d));
        } else {
            loadDebounce.setDuration(javafx.util.Duration.millis(scrollDebounceMillis() * 1.0d));
        }
        loadDebounce.setOnFinished(_ -> scheduleLoad(url, type));
        loadDebounce.playFromStart();
    }

    private void applyImage(Image image) {
        imageView.setImage(image);
        imageView.setVisible(true);
        fallbackInitials.setVisible(false);
        getStyleClass().remove(HAS_FALLBACK_INITIALS_STYLE_CSS);
        if (!getStyleClass().contains(HAS_IMAGE_STYLE_CSS)) {
            getStyleClass().add(HAS_IMAGE_STYLE_CSS);
        }
    }

    private void scheduleLoad(String url, String type) {
        if (!Objects.equals(url, this.currentUrl)) {
            return;
        }
        if (scrolling) {
            rescheduleDebouncedLoad(url, type);
            return;
        }
        loadImageAsync(url, type);
    }

    private void rescheduleDebouncedLoad(String url, String type) {
        if (loadDebounce == null) {
            loadDebounce = new javafx.animation.PauseTransition(javafx.util.Duration.millis(scrollDebounceMillis() * 1.0d));
        } else {
            loadDebounce.setDuration(javafx.util.Duration.millis(scrollDebounceMillis() * 1.0d));
        }
        loadDebounce.setOnFinished(_ -> scheduleLoad(url, type));
        loadDebounce.playFromStart();
    }

    private void loadImageAsync(String url, String type) {
        ImageCacheManager.loadImageAsync(url, type)
                .handle((image,error) -> {
                    if(image!=null && Objects.equals(url,currentUrl)) {
                        pendingImage.set(image); pendingUrl=url; queueUiUpdate();
                    } else if(Objects.equals(url,currentUrl) && !Objects.equals(url,fallbackUrl)) {
                        primaryFailed=true;
                        Platform.runLater(() -> {
                            if(Objects.equals(url,currentUrl) && fallbackUrl!=null && !fallbackUrl.isBlank()) loadImageUrl(fallbackUrl,fallbackType);
                        });
                    }
                    return null;
                });
    }

    private void queueUiUpdate() {
        synchronized (UI_UPDATE_LOCK) {
            PENDING_UI_UPDATES.add(this);
            if (!uiUpdateScheduled) {
                uiUpdateScheduled = true;
                Platform.runLater(this::processPendingUiUpdates);
            }
        }
    }

    private void processPendingUiUpdates() {
        synchronized (UI_UPDATE_LOCK) {
            uiUpdateScheduled = false;
            AsyncImageView view;
            while ((view = PENDING_UI_UPDATES.poll()) != null) {
                view.applyLoadedImage();
            }
        }
    }

    private void applyLoadedImage() {
        Image loadedImage = pendingImage.get();
        if (loadedImage == null || !Objects.equals(pendingUrl, currentUrl)) {
            pendingImage.set(null);
            pendingUrl = null;
            return;
        }
        Image image = pendingImage.getAndSet(null);
        pendingUrl = null;
        imageView.setImage(image);
        imageView.setVisible(true);
        fallbackInitials.setVisible(false);
        getStyleClass().remove(HAS_FALLBACK_INITIALS_STYLE_CSS);
        if (!getStyleClass().contains(HAS_IMAGE_STYLE_CSS)) {
            getStyleClass().add(HAS_IMAGE_STYLE_CSS);
        }
    }

    public void clearImage() {
        primaryUrl=null; primaryType=null; primaryFailed=false; fallbackUrl=null; fallbackType=null;
        clearImageState();
    }
    private void clearImageState() {
        if (loadDebounce != null) {
            loadDebounce.stop();
        }
        this.currentUrl = null;
        this.pendingImage.set(null);
        this.pendingUrl = null;
        imageView.setImage(null);
        imageView.setVisible(false);
        fallbackInitials.setVisible(true);
        if (!getStyleClass().contains(HAS_FALLBACK_INITIALS_STYLE_CSS)) {
            getStyleClass().add(HAS_FALLBACK_INITIALS_STYLE_CSS);
        }
        getStyleClass().remove(HAS_IMAGE_STYLE_CSS);
    }
}
