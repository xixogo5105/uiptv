package com.uiptv.widget;

import com.uiptv.util.I18n;
import com.uiptv.util.PlayerPathDisplayName;
import javafx.geometry.Insets;
import javafx.geometry.Pos;
import javafx.scene.control.Button;
import javafx.scene.control.RadioButton;
import javafx.scene.control.TextInputControl;
import javafx.scene.control.Tooltip;
import javafx.scene.layout.HBox;
import javafx.scene.layout.Priority;
import javafx.util.Duration;

public class ExternalPlayerPathCard extends PlayerOptionCard {
    private static final double BROWSE_BUTTON_WIDTH = 40;
    private static final double BROWSE_BUTTON_HEIGHT = 36;

    public ExternalPlayerPathCard(String title,
                                  String description,
                                  RadioButton defaultSelector,
                                  TextInputControl pathField,
                                  Button browseButton) {
        super(title, description, defaultSelector, createPathChooserContent(pathField, browseButton));
        pathField.textProperty().addListener((observable, previousPath, currentPath) ->
                setTitle(PlayerPathDisplayName.withPlayerName(title, currentPath)));
        setTitle(PlayerPathDisplayName.withPlayerName(title, pathField.getText()));
    }

    private static HBox createPathChooserContent(TextInputControl pathField, Button browseButton) {
        pathField.getStyleClass().add("settings-player-path-field");
        pathField.setMinWidth(0);
        pathField.setMaxWidth(Double.MAX_VALUE);
        HBox.setHgrow(pathField, Priority.ALWAYS);

        Tooltip browseTooltip = new Tooltip(I18n.tr("autoBrowse"));
        browseTooltip.setShowDelay(Duration.millis(150));

        browseButton.setText("...");
        browseButton.setTooltip(browseTooltip);
        browseButton.setAccessibleText(I18n.tr("autoBrowse"));
        browseButton.getStyleClass().add("settings-player-browse-button");
        browseButton.setDisable(false);
        browseButton.setMinSize(BROWSE_BUTTON_WIDTH, BROWSE_BUTTON_HEIGHT);
        browseButton.setPrefSize(BROWSE_BUTTON_WIDTH, BROWSE_BUTTON_HEIGHT);
        browseButton.setMaxSize(BROWSE_BUTTON_WIDTH, BROWSE_BUTTON_HEIGHT);
        UiRenderQuality.optimizeTextNode(browseButton);

        HBox pathBox = new HBox(pathField);
        pathBox.setAlignment(Pos.CENTER_LEFT);
        pathBox.setPadding(new Insets(3));
        pathBox.getStyleClass().add("settings-player-field-row");
        pathBox.setMinWidth(0);
        pathBox.setMaxWidth(Double.MAX_VALUE);
        HBox.setHgrow(pathBox, Priority.ALWAYS);

        HBox pathRow = new HBox(8, pathBox, browseButton);
        pathRow.setAlignment(Pos.CENTER_LEFT);
        pathRow.setMinWidth(0);
        pathRow.setMaxWidth(Double.MAX_VALUE);
        HBox.setHgrow(pathRow, Priority.ALWAYS);
        return pathRow;
    }
}
