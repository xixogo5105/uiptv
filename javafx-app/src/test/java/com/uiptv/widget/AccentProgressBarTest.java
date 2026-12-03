package com.uiptv.widget;

import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

import static com.uiptv.testsupport.FxTestSupport.initJavaFx;
import static com.uiptv.testsupport.FxTestSupport.runOnFxThread;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

class AccentProgressBarTest {
    @BeforeAll
    static void setUpJavaFx() throws Exception {
        initJavaFx();
    }

    @Test
    void completionStyleTracksProgress() throws Exception {
        AccentProgressBar progressBar = runOnFxThread(() -> new AccentProgressBar(0.5));

        assertFalse(runOnFxThread(() -> progressBar.getStyleClass().contains("progress-complete")));

        runOnFxThread(() -> {
            progressBar.setProgress(1.0);
            return null;
        });

        assertTrue(runOnFxThread(() -> progressBar.getStyleClass().contains("progress-complete")));

        runOnFxThread(() -> {
            progressBar.setProgress(0.75);
            return null;
        });

        assertFalse(runOnFxThread(() -> progressBar.getStyleClass().contains("progress-complete")));
    }
}
