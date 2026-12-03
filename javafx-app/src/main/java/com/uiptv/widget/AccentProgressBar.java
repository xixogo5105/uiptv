package com.uiptv.widget;

import javafx.scene.control.ProgressBar;
import javafx.scene.control.ProgressIndicator;

/** A themed determinate bar that uses the stronger accent once the operation completes. */
public final class AccentProgressBar extends ProgressBar {
    private static final String COMPLETE_STYLE_CLASS = "progress-complete";

    public AccentProgressBar() {
        super(ProgressIndicator.INDETERMINATE_PROGRESS);
        watchProgress();
    }

    public AccentProgressBar(double progress) {
        super(progress);
        watchProgress();
    }

    private void watchProgress() {
        progressProperty().addListener((_, _, progress) -> updateCompleteStyle(progress.doubleValue()));
        updateCompleteStyle(getProgress());
    }

    private void updateCompleteStyle(double progress) {
        if (progress >= 1.0) {
            if (!getStyleClass().contains(COMPLETE_STYLE_CLASS)) {
                getStyleClass().add(COMPLETE_STYLE_CLASS);
            }
        } else {
            getStyleClass().remove(COMPLETE_STYLE_CLASS);
        }
    }
}
