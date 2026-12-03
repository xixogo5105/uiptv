package com.uiptv.ui;

import javafx.geometry.Rectangle2D;
import javafx.scene.Scene;
import javafx.scene.input.KeyCode;
import javafx.scene.layout.Pane;
import javafx.scene.layout.Region;
import javafx.stage.Modality;
import javafx.stage.Screen;
import javafx.stage.Stage;

final class AccountWorkflowPopup {
    private static final double WIDTH_FRACTION = 0.8;
    private static final double PREFERRED_HEIGHT = 820;

    private AccountWorkflowPopup() {
    }

    static Stage create(Stage owner, String title, Region content) {
        Screen screen = owner == null ? Screen.getPrimary()
                : Screen.getScreensForRectangle(owner.getX(), owner.getY(), owner.getWidth(), owner.getHeight())
                        .stream().findFirst().orElse(Screen.getPrimary());
        Rectangle2D bounds = screen.getVisualBounds();
        double width = bounds.getWidth() * WIDTH_FRACTION;
        double height = Math.min(PREFERRED_HEIGHT, bounds.getHeight() * 0.85);

        Stage popup = new Stage();
        if (owner != null) {
            popup.initOwner(owner);
        }
        popup.initModality(owner == null ? Modality.APPLICATION_MODAL : Modality.WINDOW_MODAL);
        popup.setTitle(title);
        Scene scene = new Scene(content, width, height);
        RootApplication.applyThemeToPopupScene(scene);
        popup.setScene(scene);
        popup.setWidth(width);
        popup.setHeight(height);
        popup.setMaximized(true);
        popup.setX(bounds.getMinX() + (bounds.getWidth() - width) / 2);
        popup.setY(bounds.getMinY() + (bounds.getHeight() - height) / 2);
        scene.setOnKeyPressed(event -> {
            if (event.getCode() == KeyCode.ESCAPE) {
                popup.close();
            }
        });
        return popup;
    }

    static void release(Stage popup) {
        Scene scene = popup.getScene();
        scene.getPreferences().colorSchemeProperty().unbind();
        scene.setOnKeyPressed(null);
        scene.setRoot(new Pane());
        popup.setScene(null);
    }
}
