package com.uiptv.ui;

import com.uiptv.testsupport.DbBackedUiTest;
import com.uiptv.testsupport.FxTestSupport;
import com.uiptv.util.I18n;
import javafx.scene.Node;
import javafx.scene.Parent;
import javafx.scene.control.Button;
import javafx.scene.control.Label;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

import static com.uiptv.testsupport.FxTestSupport.runOnFxThread;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

class ConfigurationUIFooterFeedbackTest extends DbBackedUiTest {

    @BeforeAll
    static void initializeJavaFx() throws Exception {
        FxTestSupport.initJavaFx();
    }

    @Test
    void saveAndRestoreButtonsCanShowCompletionFeedback() throws Exception {
        ConfigurationUI ui = runOnFxThread(() -> new ConfigurationUI(null, null));
        Button saveButton = runOnFxThread(() -> findFooterButton(ui, I18n.tr("commonSave")));
        Button restoreButton = runOnFxThread(() -> findFooterButton(ui, I18n.tr("autoRestore")));

        assertNotNull(saveButton);
        assertNotNull(restoreButton);

        // Exercise the completion presentation directly. Firing Save/Restore runs real persistence
        // actions and can open restart or confirmation dialogs, which these headless tests must avoid.
        runOnFxThread(() -> {
            ui.showSettingsActionFeedback(saveButton, "configSettingsSaved");
            return null;
        });
        assertSuccessFeedback(saveButton, "configSettingsSaved");

        runOnFxThread(() -> {
            ui.showSettingsActionFeedback(restoreButton, "configSettingsRestored");
            return null;
        });
        assertSuccessFeedback(restoreButton, "configSettingsRestored");
    }

    private static void assertSuccessFeedback(Button button, String messageKey) throws Exception {
        Label checkmark = runOnFxThread(() -> (Label) button.getGraphic());
        assertNotNull(checkmark);
        assertEquals("✓", runOnFxThread(checkmark::getText));
        assertEquals(I18n.tr(messageKey), runOnFxThread(button::getAccessibleText));
        assertTrue(runOnFxThread(() -> button.getStyleClass().contains("settings-footer-button-success")));
    }

    private static Button findFooterButton(Node root, String text) {
        if (root instanceof Button button
                && button.getStyleClass().contains("settings-footer-button")
                && text.equals(button.getText())) {
            return button;
        }
        if (root instanceof Parent parent) {
            for (Node child : parent.getChildrenUnmodifiable()) {
                Button found = findFooterButton(child, text);
                if (found != null) {
                    return found;
                }
            }
        }
        return null;
    }
}
