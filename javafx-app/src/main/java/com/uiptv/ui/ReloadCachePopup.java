package com.uiptv.ui;

import com.uiptv.model.Account;
import com.uiptv.util.I18n;
import javafx.stage.Stage;

import java.util.List;

public final class ReloadCachePopup {
    private ReloadCachePopup() {
    }

    public static void showPopup(Stage owner) {
        showPopup(owner, null);
    }

    public static void showPopup(Stage owner, List<Account> preselectedAccounts) {
        showPopup(owner, preselectedAccounts, null);
    }

    public static void showPopup(Stage owner, List<Account> preselectedAccounts, Runnable onAccountsDeleted) {
        showPopup(owner, preselectedAccounts, onAccountsDeleted, null);
    }

    public static void showPopup(Stage owner, List<Account> preselectedAccounts, Runnable onAccountsDeleted,
                                 Runnable onReloadCompleted) {
        ReloadCacheInline popupContent = new ReloadCacheInline(preselectedAccounts, onAccountsDeleted, onReloadCompleted);
        Stage popupStage = AccountWorkflowPopup.create(owner, I18n.tr("autoReloadAccountsCache"), popupContent);
        popupContent.setExternalCloseHandler(popupStage::close);
        try {
            popupStage.showAndWait();
        } finally {
            popupContent.disposeExternal();
            popupContent.setExternalCloseHandler(null);
            AccountWorkflowPopup.release(popupStage);
        }
    }
}
