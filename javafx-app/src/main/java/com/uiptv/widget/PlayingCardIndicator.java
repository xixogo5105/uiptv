package com.uiptv.widget;

import javafx.geometry.Pos;
import javafx.scene.layout.StackPane;
import javafx.scene.shape.FillRule;
import javafx.scene.shape.SVGPath;

public class PlayingCardIndicator extends StackPane {
    public PlayingCardIndicator() {
        getStyleClass().add("playing-card-indicator");
        setAlignment(Pos.CENTER);
        setMinSize(14, 14);
        setPrefSize(14, 14);
        setMaxSize(14, 14);
        setMouseTransparent(true);
        setManaged(false);
        setVisible(false);

        SVGPath recordingIcon = new SVGPath();
        recordingIcon.getStyleClass().add("playing-card-recording-icon");
        recordingIcon.setContent("M7 1.5a5.5 5.5 0 1 0 0 11a5.5 5.5 0 1 0 0-11 "
                + "M7 5.5a1.5 1.5 0 1 0 0 3a1.5 1.5 0 1 0 0-3");
        recordingIcon.setFillRule(FillRule.EVEN_ODD);
        getChildren().add(recordingIcon);

    }

    /** Kept for existing callers; the playing marker never animates. */
    boolean isAnimationRunning() {
        return false;
    }
}
