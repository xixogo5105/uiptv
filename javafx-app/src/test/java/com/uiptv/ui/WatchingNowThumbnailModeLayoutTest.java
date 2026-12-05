package com.uiptv.ui;

import com.uiptv.testsupport.DbBackedUiTest;
import com.uiptv.testsupport.FxTestSupport;
import com.uiptv.widget.PillBar;
import javafx.scene.Scene;
import javafx.scene.control.TextField;
import javafx.scene.layout.GridPane;
import javafx.scene.layout.VBox;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

import java.lang.reflect.Field;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.atomic.AtomicReference;

import static com.uiptv.testsupport.FxTestSupport.runOnFxThread;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

class WatchingNowThumbnailModeLayoutTest extends DbBackedUiTest {
    @BeforeAll
    static void setUpJavaFx() throws Exception {
        FxTestSupport.initJavaFx();
    }

    @Test
    void switchingThumbnailModeKeepsTheNarrowSeriesToolbarInsideItsWidth() throws Exception {
        boolean originalMode = ThumbnailAwareUI.areThumbnailsEnabled();
        AtomicReference<VBox> rootReference = new AtomicReference<>();
        List<ToolbarBounds> bounds;
        try {
            bounds = runOnFxThread(() -> {
                ThumbnailAwareUI.notifyThumbnailModeChanged(true);
                WatchingNowUI ui = new WatchingNowUI();
                VBox root = new VBox(ui);
                rootReference.set(root);
                root.setPrefSize(760, 600);
                new Scene(root, 760, 600);

                GridPane searchRow = field(ui, "searchRow");
                List<ToolbarBounds> layouts = new ArrayList<>();
                for (boolean thumbnailsEnabled : List.of(false, true, false, true)) {
                    ThumbnailAwareUI.notifyThumbnailModeChanged(thumbnailsEnabled);
                    root.applyCss();
                    root.layout();
                    searchRow.applyCss();
                    searchRow.layout();

                    PillBar<?> modeBar = field(ui, "modePillBar");
                    TextField searchField = field(ui, "searchTextField");
                    assertTrue(searchRow.getChildren().contains(modeBar));
                    assertTrue(searchRow.getChildren().contains(searchField));
                    assertTrue(ui.getChildren().contains(field(ui, "contentPane")));
                    layouts.add(new ToolbarBounds(
                            searchRow.getChildren().size(),
                            root.getWidth(),
                            searchRow.getWidth(),
                            modeBar.getBoundsInParent().getMaxX(),
                            searchField.getBoundsInParent().getMinX(),
                            searchField.getBoundsInParent().getMaxX()
                    ));
                }
                return layouts;
            });
        } finally {
            runOnFxThread(() -> {
                VBox root = rootReference.get();
                if (root != null) {
                    root.getChildren().clear();
                }
                ThumbnailAwareUI.notifyThumbnailModeChanged(originalMode);
                return null;
            });
        }

        assertEquals(4, bounds.size());
        for (ToolbarBounds layout : bounds) {
            assertEquals(2, layout.childCount());
            assertTrue(layout.width() <= layout.parentWidth() + 1);
            assertTrue(layout.width() > 0);
            assertTrue(layout.modeBarRight() <= layout.searchFieldLeft());
            assertTrue(layout.searchFieldRight() <= layout.width() + 1);
        }
    }

    private static <T> T field(Object target, String name) throws ReflectiveOperationException {
        Field field = target.getClass().getDeclaredField(name);
        field.setAccessible(true);
        @SuppressWarnings("unchecked") T value = (T) field.get(target);
        return value;
    }

    private record ToolbarBounds(int childCount, double parentWidth, double width, double modeBarRight,
                                 double searchFieldLeft, double searchFieldRight) {
    }
}
