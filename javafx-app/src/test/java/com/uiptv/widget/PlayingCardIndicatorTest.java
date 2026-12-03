package com.uiptv.widget;

import javafx.scene.Scene;
import javafx.scene.layout.StackPane;
import javafx.scene.shape.SVGPath;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

import java.util.Objects;

import static com.uiptv.testsupport.FxTestSupport.initJavaFx;
import static com.uiptv.testsupport.FxTestSupport.runOnFxThread;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;

class PlayingCardIndicatorTest {
    @BeforeAll
    static void setUpJavaFx() throws Exception {
        initJavaFx();
    }

    @Test
    void recordingDotNeverStartsAnAnimation() throws Exception {
        runOnFxThread(() -> {
            PlayingCardIndicator indicator = new PlayingCardIndicator();

            assertFalse(indicator.isAnimationRunning());
            indicator.setVisible(true);
            assertFalse(indicator.isAnimationRunning());
            assertNotNull(indicator.lookup(".playing-card-recording-icon"));
            indicator.setVisible(false);
            assertFalse(indicator.isAnimationRunning());
            return null;
        });
    }

    @Test
    void lightThemeIndicatorUsesStrongAccentColoredRecordIcon() throws Exception {
        runOnFxThread(() -> {
            PlayingCardIndicator indicator = new PlayingCardIndicator();
            StackPane root = new StackPane(indicator);
            Scene scene = new Scene(root, 40, 40);
            scene.getStylesheets().add(Objects.requireNonNull(
                    PlayingCardIndicatorTest.class.getResource("/application.css")
            ).toExternalForm());
            root.applyCss();

            SVGPath icon = (SVGPath) indicator.lookup(".playing-card-recording-icon");
            assertEquals("EVEN_ODD", icon.getFillRule().toString());
            assertNotNull(icon.getFill());
            return null;
        });
    }
}
