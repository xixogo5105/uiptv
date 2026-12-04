package com.uiptv.widget;

import com.uiptv.ui.RootApplication;
import com.uiptv.util.I18n;
import javafx.application.Platform;
import javafx.beans.value.ChangeListener;
import javafx.geometry.NodeOrientation;
import javafx.scene.Node;
import javafx.scene.Scene;
import javafx.scene.control.Alert;
import javafx.scene.control.Button;
import javafx.scene.control.ButtonBar;
import javafx.scene.control.ButtonType;
import javafx.scene.control.Dialog;
import javafx.scene.control.Label;
import javafx.scene.effect.ColorAdjust;
import javafx.scene.effect.Effect;
import javafx.scene.layout.Region;
import javafx.scene.layout.StackPane;
import javafx.scene.shape.SVGPath;
import javafx.stage.Modality;
import javafx.stage.Stage;
import javafx.stage.Window;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.function.Consumer;

public final class ThemedDialogSupport {
    private static final String FOCUS_BRIDGE_KEY = ThemedDialogSupport.class.getName() + ".focusBridge";
    private static final double DEFAULT_DIALOG_WIDTH = 560;
    private static final double DEFAULT_CONTENT_WIDTH = 492;

    private ThemedDialogSupport() {
    }

    public static void prepare(Dialog<?> dialog, Window ownerWindow, String styleClass) {
        Window resolvedOwnerWindow = ownerWindow == null ? activeOwnerWindow() : ownerWindow;
        dialog.initModality(resolvedOwnerWindow == null ? Modality.APPLICATION_MODAL : Modality.WINDOW_MODAL);
        if (resolvedOwnerWindow != null) {
            dialog.initOwner(resolvedOwnerWindow);
        }
        dialog.getDialogPane().getStyleClass().add("uiptv-modal-dialog");
        if (styleClass != null && !styleClass.isBlank()) {
            dialog.getDialogPane().getStyleClass().add(styleClass);
        }
        decorateAlert(dialog);
        styleDialogButtons(dialog);
        String theme = RootApplication.getCurrentTheme();
        if (theme != null) {
            dialog.getDialogPane().getStylesheets().add(theme);
        }
        dialog.getDialogPane().setNodeOrientation(
                I18n.isCurrentLocaleRtl() ? NodeOrientation.RIGHT_TO_LEFT : NodeOrientation.LEFT_TO_RIGHT
        );
        dialog.getDialogPane().setMinWidth(Region.USE_PREF_SIZE);
        dialog.getDialogPane().setPrefWidth(DEFAULT_DIALOG_WIDTH);
        dialog.setOnShown(_ -> {
            wrapDialogText(dialog);
            installFocusBridge(dialog, resolvedOwnerWindow);
            focusDialogRepeatedly(dialog);
        });
        dialog.setOnHidden(_ -> {
            uninstallFocusBridge(dialog);
            restoreOwnerFocus(dialog.getOwner());
        });
    }

    public static void styleDialogButtons(Dialog<?> dialog) {
        if (dialog == null || dialog.getDialogPane() == null) {
            return;
        }
        for (ButtonType buttonType : dialog.getDialogPane().getButtonTypes()) {
            Button button = (Button) dialog.getDialogPane().lookupButton(buttonType);
            if (button == null) {
                continue;
            }
            ButtonBar.ButtonData data = buttonType.getButtonData();
            addStyleClass(button, data != null && data.isDefaultButton()
                    ? "uiptv-dialog-primary-button"
                    : "uiptv-dialog-secondary-button");
        }
    }

    private static void addStyleClass(Node node, String styleClass) {
        if (node != null && styleClass != null && !node.getStyleClass().contains(styleClass)) {
            node.getStyleClass().add(styleClass);
        }
    }

    private static void decorateAlert(Dialog<?> dialog) {
        if (!(dialog instanceof Alert alert)) {
            return;
        }
        dialog.getDialogPane().getStyleClass().add("uiptv-native-alert-dialog");
        Alert.AlertType alertType = alert.getAlertType();
        String styleClass = alertStyleClass(alertType);
        if (styleClass == null) {
            return;
        }
        dialog.getDialogPane().getStyleClass().add(styleClass);
        if (alert.getHeaderText() == null || alert.getHeaderText().isBlank()) {
            alert.setHeaderText(defaultAlertHeader(alertType));
        }
        alert.setGraphic(createAlertGraphic(alertType));
    }

    private static String alertStyleClass(Alert.AlertType alertType) {
        return switch (alertType) {
            case CONFIRMATION -> "uiptv-confirm-dialog";
            case ERROR -> "uiptv-error-dialog";
            case WARNING -> "uiptv-warning-dialog";
            case INFORMATION -> "uiptv-info-dialog";
            default -> null;
        };
    }

    private static String defaultAlertHeader(Alert.AlertType alertType) {
        return switch (alertType) {
            case CONFIRMATION -> I18n.tr("commonConfirm");
            case ERROR -> I18n.tr("commonError");
            case INFORMATION -> I18n.tr("commonInfo");
            case WARNING -> I18n.tr("commonInfo");
            default -> "";
        };
    }

    private static StackPane createAlertGraphic(Alert.AlertType alertType) {
        SVGPath backdrop = new SVGPath();
        backdrop.setContent(alertType == Alert.AlertType.WARNING
                ? "M22 3 L42 39 H2 Z"
                : "M22 2 A20 20 0 1 0 22 42 A20 20 0 1 0 22 2 Z");
        backdrop.getStyleClass().add("uiptv-dialog-glyph-background");

        SVGPath glyph = new SVGPath();
        glyph.setContent(switch (alertType) {
            case CONFIRMATION -> "M17 14 C17 9 20.5 6 25 6 C30 6 33 9.5 33 14 C33 18 30.5 20.5 27 23 C24.5 24.8 24 26 24 29 H20 C20 24 21 21.5 24.5 19 C27 17.3 29 16 29 14 C29 11.8 27.5 10 25 10 C22.5 10 21 11.5 21 14 Z M22 33 A2.5 2.5 0 1 0 22 38 A2.5 2.5 0 1 0 22 33 Z";
            case ERROR -> "M15 17 L19 13 L24 18 L29 13 L33 17 L28 22 L33 27 L29 31 L24 26 L19 31 L15 27 L20 22 Z";
            case WARNING -> "M20 12 H24 V25 H20 Z M22 28 A2.5 2.5 0 1 0 22 33 A2.5 2.5 0 1 0 22 28 Z";
            case INFORMATION -> "M20 18 H24 V34 H20 Z M22 9 A2.5 2.5 0 1 0 22 14 A2.5 2.5 0 1 0 22 9 Z";
            default -> "";
        });
        glyph.getStyleClass().add("uiptv-dialog-glyph-mark");

        StackPane shell = new StackPane(backdrop, glyph);
        shell.getStyleClass().addAll("uiptv-dialog-glyph", alertStyleClass(alertType));
        shell.setMinSize(44, 44);
        shell.setPrefSize(44, 44);
        shell.setMaxSize(44, 44);
        return shell;
    }

    public static <T> Optional<T> showAndWait(Dialog<T> dialog, Window ownerWindow) {
        Window effectiveOwnerWindow = dialog.getOwner() == null ? ownerWindow : dialog.getOwner();
        Runnable removeOwnerDimming = applyOwnerDimming(effectiveOwnerWindow);
        try {
            Platform.runLater(() -> focusDialogRepeatedly(dialog));
            return dialog.showAndWait();
        } finally {
            removeOwnerDimming.run();
            uninstallFocusBridge(dialog);
            restoreOwnerFocus(effectiveOwnerWindow);
        }
    }

    public static Optional<ButtonType> showChoice(String title,
                                                  Node content,
                                                  List<ButtonType> buttons,
                                                  ButtonType fallbackButton) {
        return showChoice(title, content, buttons, fallbackButton, null);
    }

    public static Optional<ButtonType> showChoice(String title,
                                                  Node content,
                                                  List<ButtonType> buttons,
                                                  ButtonType fallbackButton,
                                                  Consumer<Map<ButtonType, Button>> buttonConfigurer) {
        return showChoice(title, content, buttons, fallbackButton, buttonConfigurer, activeOwnerWindow(), "uiptv-alert-dialog");
    }

    public static Optional<ButtonType> showChoice(String title,
                                                  Node content,
                                                  List<ButtonType> buttons,
                                                  ButtonType fallbackButton,
                                                  Consumer<Map<ButtonType, Button>> buttonConfigurer,
                                                  Window ownerWindow,
                                                  String styleClass) {
        ButtonType fallback = fallbackButton == null
                ? new ButtonType(I18n.tr("commonClose"), ButtonBar.ButtonData.CANCEL_CLOSE)
                : fallbackButton;
        List<ButtonType> safeButtons = buttons == null || buttons.isEmpty()
                ? List.of(fallback)
                : buttons.stream().filter(Objects::nonNull).toList();
        if (safeButtons.isEmpty()) {
            safeButtons = List.of(fallback);
        }

        Dialog<ButtonType> dialog = new Dialog<>();
        dialog.setTitle(Objects.toString(title, ""));
        dialog.setHeaderText(Objects.toString(title, ""));
        Node safeContent = content == null ? new Label("") : content;
        dialog.getDialogPane().setContent(safeContent);
        dialog.getDialogPane().getButtonTypes().setAll(safeButtons);
        dialog.setResultConverter(buttonType -> buttonType == null ? fallback : buttonType);
        prepare(dialog, ownerWindow, styleClass);
        applyContentPreferredSize(dialog, safeContent);

        if (buttonConfigurer != null) {
            buttonConfigurer.accept(dialogButtons(dialog));
        }

        return showAndWait(dialog, ownerWindow).or(() -> Optional.of(fallback));
    }

    private static Map<ButtonType, Button> dialogButtons(Dialog<?> dialog) {
        Map<ButtonType, Button> renderedButtons = new LinkedHashMap<>();
        for (ButtonType buttonType : dialog.getDialogPane().getButtonTypes()) {
            Button button = (Button) dialog.getDialogPane().lookupButton(buttonType);
            if (button != null) {
                renderedButtons.put(buttonType, button);
            }
        }
        return Map.copyOf(renderedButtons);
    }

    private static void applyContentPreferredSize(Dialog<?> dialog, Node content) {
        if (!(content instanceof Region region)) {
            return;
        }
        double prefWidth = region.getPrefWidth();
        if (prefWidth > 0 && prefWidth != Region.USE_COMPUTED_SIZE) {
            dialog.getDialogPane().setPrefWidth(Math.max(DEFAULT_DIALOG_WIDTH, prefWidth));
        }
        double prefHeight = region.getPrefHeight();
        if (prefHeight > 0 && prefHeight != Region.USE_COMPUTED_SIZE) {
            dialog.getDialogPane().setPrefHeight(prefHeight);
        }
    }

    public static Window primaryOwnerWindow() {
        return RootApplication.getPrimaryStage();
    }

    public static Window activeOwnerWindow() {
        Window primaryWindow = primaryOwnerWindow();
        return Window.getWindows().stream()
                .filter(Window::isShowing)
                .filter(Window::isFocused)
                .findFirst()
                .or(() -> Window.getWindows().stream()
                        .filter(Window::isShowing)
                        .filter(window -> window != primaryWindow)
                        .reduce((_, latest) -> latest))
                .orElse(primaryWindow);
    }

    public static Window ownerWindowOf(javafx.scene.Node owner) {
        if (owner != null && owner.getScene() != null) {
            return owner.getScene().getWindow();
        }
        return activeOwnerWindow();
    }

    private static Runnable applyOwnerDimming(Window ownerWindow) {
        if (ownerWindow == null || ownerWindow.getScene() == null || ownerWindow.getScene().getRoot() == null) {
            return () -> {
            };
        }
        Node ownerRoot = ownerWindow.getScene().getRoot();
        Effect previousEffect = ownerRoot.getEffect();
        ColorAdjust dimEffect = new ColorAdjust();
        dimEffect.setBrightness(-0.30);
        dimEffect.setSaturation(-0.18);
        ownerRoot.setEffect(dimEffect);
        return () -> ownerRoot.setEffect(previousEffect);
    }

    private static void installFocusBridge(Dialog<?> dialog, Window ownerWindow) {
        Scene scene = dialog.getDialogPane().getScene();
        if (scene == null || scene.getWindow() == null) {
            return;
        }
        Window dialogWindow = scene.getWindow();
        uninstallFocusBridge(dialog);

        ChangeListener<Boolean> ownerFocusListener = (_, _, focused) -> {
            if (Boolean.TRUE.equals(focused) && dialog.isShowing()) {
                focusDialogRepeatedly(dialog);
            }
            updateDialogAlwaysOnTop(dialog);
        };
        ChangeListener<Boolean> dialogFocusListener = (_, _, focused) -> {
            if (Boolean.FALSE.equals(focused) && dialog.isShowing() && isAnyApplicationWindowFocused()) {
                focusDialogRepeatedly(dialog);
            }
            updateDialogAlwaysOnTop(dialog);
        };

        if (ownerWindow != null) {
            ownerWindow.focusedProperty().addListener(ownerFocusListener);
        }
        dialogWindow.focusedProperty().addListener(dialogFocusListener);
        if (dialogWindow instanceof Stage stage) {
            stage.setAlwaysOnTop(true);
        }
        dialog.getDialogPane().getProperties().put(
                FOCUS_BRIDGE_KEY,
                new FocusBridge(ownerWindow, dialogWindow, ownerFocusListener, dialogFocusListener)
        );
        Platform.runLater(() -> updateDialogAlwaysOnTop(dialog));
    }

    private static void uninstallFocusBridge(Dialog<?> dialog) {
        Object bridge = dialog.getDialogPane().getProperties().remove(FOCUS_BRIDGE_KEY);
        if (bridge instanceof FocusBridge focusBridge) {
            focusBridge.uninstall();
        }
    }

    private static void updateDialogAlwaysOnTop(Dialog<?> dialog) {
        Scene scene = dialog.getDialogPane().getScene();
        if (scene == null || !(scene.getWindow() instanceof Stage stage)) {
            return;
        }
        stage.setAlwaysOnTop(dialog.isShowing() && isAnyApplicationWindowFocused());
    }

    private static boolean isAnyApplicationWindowFocused() {
        return Window.getWindows().stream().anyMatch(Window::isFocused);
    }

    private static void focusDialogRepeatedly(Dialog<?> dialog) {
        focusDialog(dialog);
        Platform.runLater(() -> {
            focusDialog(dialog);
            Platform.runLater(() -> focusDialog(dialog));
        });
    }

    private static void focusDialog(Dialog<?> dialog) {
        if (dialog == null || !dialog.isShowing()) {
            return;
        }
        Scene scene = dialog.getDialogPane().getScene();
        if (scene == null || scene.getWindow() == null) {
            return;
        }
        Window window = scene.getWindow();
        window.requestFocus();
        if (window instanceof Stage stage) {
            stage.toFront();
            stage.requestFocus();
        }
        Node focusTarget = findFocusTarget(dialog);
        if (focusTarget != null) {
            Platform.runLater(focusTarget::requestFocus);
        }
    }

    private static void wrapDialogText(Dialog<?> dialog) {
        wrapLabel(dialog.getDialogPane().lookup(".content.label"));
        wrapLabel(dialog.getDialogPane().lookup(".header-panel .label"));
    }

    private static void wrapLabel(Node node) {
        if (node instanceof Label label) {
            label.setWrapText(true);
            label.setMinWidth(0);
            label.setPrefWidth(DEFAULT_CONTENT_WIDTH);
            label.setMaxWidth(DEFAULT_CONTENT_WIDTH);
        }
    }

    private static Node findFocusTarget(Dialog<?> dialog) {
        Node textInput = dialog.getDialogPane().lookup(".text-input");
        if (isFocusable(textInput)) {
            return textInput;
        }
        for (ButtonType buttonType : dialog.getDialogPane().getButtonTypes()) {
            if (buttonType.getButtonData() == ButtonBar.ButtonData.OK_DONE) {
                Button button = (Button) dialog.getDialogPane().lookupButton(buttonType);
                if (isFocusable(button)) {
                    return button;
                }
            }
        }
        for (ButtonType buttonType : dialog.getDialogPane().getButtonTypes()) {
            Button button = (Button) dialog.getDialogPane().lookupButton(buttonType);
            if (isFocusable(button)) {
                return button;
            }
        }
        return dialog.getDialogPane();
    }

    private static boolean isFocusable(Node node) {
        return node != null && node.isVisible() && !node.isDisabled();
    }

    private static void restoreOwnerFocus(Window ownerWindow) {
        if (ownerWindow == null || !ownerWindow.isShowing()) {
            return;
        }
        Platform.runLater(() -> {
            if (ownerWindow instanceof Stage stage) {
                stage.toFront();
                stage.requestFocus();
                return;
            }
            ownerWindow.requestFocus();
        });
    }

    private record FocusBridge(Window ownerWindow,
                               Window dialogWindow,
                               ChangeListener<Boolean> ownerFocusListener,
                               ChangeListener<Boolean> dialogFocusListener) {
        private void uninstall() {
            if (ownerWindow != null) {
                ownerWindow.focusedProperty().removeListener(ownerFocusListener);
            }
            dialogWindow.focusedProperty().removeListener(dialogFocusListener);
            if (dialogWindow instanceof Stage stage) {
                stage.setAlwaysOnTop(false);
            }
        }
    }
}
