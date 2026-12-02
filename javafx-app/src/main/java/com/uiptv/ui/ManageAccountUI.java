package com.uiptv.ui;

import com.uiptv.util.I18n;

import com.uiptv.api.Callback;
import com.uiptv.model.Account;
import com.uiptv.model.AccountInfo;
import com.uiptv.service.AccountInfoService;
import com.uiptv.service.AccountService;
import com.uiptv.service.CacheService;
import com.uiptv.service.CacheServiceImpl;
import com.uiptv.service.HandshakeService;
import com.uiptv.util.AccountType;
import com.uiptv.util.AccountCopyUtil;
import com.uiptv.widget.*;
import javafx.animation.KeyFrame;
import javafx.animation.Timeline;
import javafx.application.Platform;
import javafx.concurrent.Task;
import javafx.geometry.Insets;
import javafx.geometry.Pos;
import javafx.scene.Node;
import javafx.scene.control.*;
import javafx.scene.layout.FlowPane;
import javafx.scene.layout.HBox;
import javafx.scene.layout.Priority;
import javafx.scene.layout.Region;
import javafx.scene.layout.VBox;
import javafx.stage.FileChooser;
import javafx.stage.Stage;
import javafx.util.Duration;

import java.io.File;
import java.util.*;
import java.util.concurrent.atomic.AtomicBoolean;

import static com.uiptv.model.Account.CACHE_SUPPORTED;
import static com.uiptv.util.AccountType.STALKER_PORTAL;
import static com.uiptv.util.StringUtils.*;
import static com.uiptv.widget.DialogAlert.showDialog;
import static com.uiptv.widget.UIptvAlert.showErrorAlert;
import static com.uiptv.widget.UIptvAlert.showMessageAlert;
import static com.uiptv.widget.UIptvAlert.showConfirmationAlert;

public class ManageAccountUI extends VBox {
    public static final String PRIMARY_MAC_ADDRESS_HINT_KEY = "managePrimaryMacAddressHint";
    private static final String DEFAULT_TIMEZONE = "Europe/London";
    private static final String STYLE_MANAGE_ACCOUNT_COMPACT_ACTION = "manage-account-compact-action";
    private static final double ACTION_BUTTON_GAP = 6;
    private static final double ACTION_ROW_EXTRA_SPACE = 12;
    private static final double MAC_ADDRESS_LIST_PREF_HEIGHT = 136;
    final FileChooser fileChooser = new FileChooser();
    final Button browserButtonM3u8Path = new Button(I18n.tr("autoBrowse"));
    final UIptvText m3u8Path = new UIptvText("m3u8Path", "manageM3u8FilePathUrlPrompt", 5);
    private final HBox m3u8PathBrowserRow = new HBox(6, m3u8Path, browserButtonM3u8Path);
    private final PillBar<AccountType> accountTypePillBar = new PillBar<>(AccountType::getDisplay, AccountType::name);
    private final UIptvText name = new UIptvText("name", "manageAccountNameMustBeUniquePrompt", 5);
    private final UIptvText username = new UIptvText("username", "manageUserNamePrompt", 5);
    private final UIptvText password = new UIptvText("password", "managePasswordPrompt", 5);
    private final UIptvCombo xtremeUsername = new UIptvCombo("xtremeUsername", "manageUserNamePrompt", 220);
    private final Hyperlink manageXtremeCredentialsLink = new Hyperlink(I18n.tr("autoManage"));
    private final HBox xtremeUsernameContainer = new HBox(5, xtremeUsername, manageXtremeCredentialsLink);
    private final UIptvText url = new UIptvText("url", "manageUrlPrompt", 5);
    private final UIptvText epg = new UIptvText("epg", "manageEpgPrompt", 5);
    private final UIptvCombo macAddress = new UIptvCombo("macAddress", PRIMARY_MAC_ADDRESS_HINT_KEY, 350);
    private final UIptvTextArea macAddressList = new UIptvTextArea("macAddress", "manageMacAddressListPrompt", 5);
    private final Hyperlink verifyMacsLink = new Hyperlink(I18n.tr("autoVerify"));
    private final Hyperlink manageMacsLink = new Hyperlink(I18n.tr("autoManage"));
    private final Label pipeLabel = new Label("|");
    private final UIptvText serialNumber = new UIptvText("serialNumber", "manageSerialNumberPrompt", 5);
    private final UIptvText deviceId1 = new UIptvText("deviceId1", "manageDeviceId1Prompt", 5);
    private final UIptvText deviceId2 = new UIptvText("deviceId2", "manageDeviceId2Prompt", 5);
    private final UIptvText signature = new UIptvText("signature", "manageSignaturePrompt", 5);
    private final CheckBox pinToTopCheckBox = new CheckBox(I18n.tr("autoPinAccountOnTop"));
    private final CheckBox resolveChainAndDeepRedirectsCheckBox = new CheckBox(I18n.tr("manageResolveChainAndDeepRedirects"));
    private final CheckBox webPlaybackProxyCheckBox = new CheckBox(I18n.tr("manageWebPlaybackProxy"));
    private final SwitchToggle pinToTopSwitch = new SwitchToggle();
    private final SwitchToggle disableCachingSwitch = new SwitchToggle();
    private final SwitchToggle parentalLockSwitch = new SwitchToggle();
    private final SwitchToggle resolveChainAndDeepRedirectsSwitch = new SwitchToggle();
    private final SwitchToggle webPlaybackProxySwitch = new SwitchToggle();
    private final UIptvCombo httpMethodCombo = new UIptvCombo("httpMethod", "manageHttpMethodPrompt", 150);
    private final UIptvCombo timezoneCombo = new UIptvCombo("timezone", "manageTimezonePrompt", 250);
    private final ProminentButton saveButton = new ProminentButton(I18n.tr("commonSave"));
    private final DangerousButton deleteButton = new DangerousButton(I18n.tr("autoDeleteAccount"));
    private final Button clearButton = new Button(I18n.tr("autoClearData"));
    private final Button refreshChannelsButton = new Button(I18n.tr("autoReloadCache"));
    private final CacheService cacheService = new CacheServiceImpl();
    private final AccountInfoService accountInfoService = AccountInfoService.getInstance();
    private final VBox formContainer = new VBox();
    private final ManageAccountInfoPane accountInfoPane = new ManageAccountInfoPane();
    private final ManageAccountXtremeCredentialsHelper xtremeCredentialsHelper =
            new ManageAccountXtremeCredentialsHelper(xtremeUsername, username, password, manageXtremeCredentialsLink, xtremeUsernameContainer);
    private FlowPane macAddressContainer;
    private VBox actionSection;
    private HBox wideActionRow;
    private FlowPane wrappedActionPane;
    private Region actionSpacer;
    private boolean actionLayoutWrapped;
    private Node pinToTopSwitchRow;
    private Node disableCachingSwitchRow;
    private Node resolveChainAndDeepRedirectsSwitchRow;
    private Node webPlaybackProxySwitchRow;
    private Node parentalLockSwitchRow;
    AccountService service = AccountService.getInstance();
    private String accountId;
    private String originalAccountName;
    private Callback<Object> onSaveCallback;
    private Timeline saveSuccessTimeline;
    private AccountType selectedAccountType = STALKER_PORTAL;
    private boolean syncingAccountTypeSelection;

    public ManageAccountUI() {
        initWidgets();
    }

    public void addCallbackHandler(Callback<Object> onSaveCallback) {
        this.onSaveCallback = onSaveCallback;
    }

    private void initWidgets() {
        setPadding(Insets.EMPTY);
        setSpacing(0);
        formContainer.getStyleClass().add("manage-account-form");
        formContainer.setPadding(new Insets(6));
        formContainer.setSpacing(6);
        formContainer.setFillWidth(true);

        ScrollPane scrollPane = new ScrollPane(formContainer);
        scrollPane.setFitToWidth(true);
        scrollPane.setHbarPolicy(ScrollPane.ScrollBarPolicy.NEVER);
        scrollPane.setVbarPolicy(ScrollPane.ScrollBarPolicy.AS_NEEDED);
        scrollPane.setPannable(true);
        scrollPane.getStyleClass().add("transparent-scroll-pane");
        VBox.setVgrow(scrollPane, Priority.ALWAYS);
        getChildren().setAll(scrollPane);

        saveButton.getStyleClass().add("manage-account-header-save");
        deleteButton.getStyleClass().add("manage-account-delete-button");
        Label deleteWarningIcon = new Label("⚠");
        deleteWarningIcon.getStyleClass().add("manage-account-delete-icon");
        deleteButton.setGraphic(deleteWarningIcon);
        saveButton.setMinWidth(72);
        saveButton.setPrefWidth(86);
        saveButton.setMaxWidth(Region.USE_PREF_SIZE);
        saveButton.setMinHeight(30);
        refreshChannelsButton.setMinWidth(92);
        refreshChannelsButton.setPrefWidth(106);
        refreshChannelsButton.setMaxWidth(Region.USE_PREF_SIZE);
        m3u8Path.setMinWidth(180);
        browserButtonM3u8Path.setMinWidth(Region.USE_PREF_SIZE);
        browserButtonM3u8Path.setMaxWidth(Region.USE_PREF_SIZE);
        macAddress.setMinWidth(155);
        macAddress.setPrefWidth(188);
        macAddress.setMaxWidth(210);

        refreshChannelsButton.getStyleClass().add(STYLE_MANAGE_ACCOUNT_COMPACT_ACTION);
        clearButton.getStyleClass().add(STYLE_MANAGE_ACCOUNT_COMPACT_ACTION);
        deleteButton.getStyleClass().add(STYLE_MANAGE_ACCOUNT_COMPACT_ACTION);
        clearButton.setMinWidth(72);
        clearButton.setPrefWidth(84);
        clearButton.setMaxWidth(Region.USE_PREF_SIZE);
        deleteButton.setMinWidth(118);
        deleteButton.setPrefWidth(124);
        deleteButton.setMaxWidth(Region.USE_PREF_SIZE);
        accountTypePillBar.getStyleClass().add("manage-account-type-pill-bar");
        accountTypePillBar.setMaxWidth(Double.MAX_VALUE);
        name.setMaxWidth(Double.MAX_VALUE);
        url.setMaxWidth(Double.MAX_VALUE);
        m3u8Path.setMaxWidth(Double.MAX_VALUE);
        epg.setMaxWidth(Double.MAX_VALUE);
        username.setMaxWidth(Double.MAX_VALUE);
        password.setMaxWidth(Double.MAX_VALUE);
        serialNumber.setMaxWidth(Double.MAX_VALUE);
        deviceId1.setMaxWidth(Double.MAX_VALUE);
        deviceId2.setMaxWidth(Double.MAX_VALUE);
        signature.setMaxWidth(Double.MAX_VALUE);
        macAddressList.setMaxWidth(Double.MAX_VALUE);
        macAddressList.setPrefHeight(MAC_ADDRESS_LIST_PREF_HEIGHT);
        httpMethodCombo.setMaxWidth(Double.MAX_VALUE);
        timezoneCombo.setMaxWidth(Double.MAX_VALUE);
        xtremeUsername.setMinWidth(150);
        xtremeUsername.setPrefWidth(220);
        xtremeUsername.setMaxWidth(240);
        HBox.setHgrow(xtremeUsername, Priority.NEVER);
        m3u8PathBrowserRow.getStyleClass().add("manage-account-path-browser-row");
        m3u8PathBrowserRow.setAlignment(Pos.CENTER_LEFT);
        m3u8PathBrowserRow.setMinWidth(0);
        m3u8PathBrowserRow.setMaxWidth(Double.MAX_VALUE);
        HBox.setHgrow(m3u8Path, Priority.ALWAYS);

        macAddressList.textProperty().addListener((observable, oldVal, newVal) -> setupMacAddressByList(newVal));

        verifyMacsLink.setVisible(false);
        verifyMacsLink.managedProperty().bind(verifyMacsLink.visibleProperty());
        verifyMacsLink.getStyleClass().add("manage-mac-action-link");
        verifyMacsLink.setOnAction(event -> verifyMacAddresses());

        manageMacsLink.setVisible(false);
        manageMacsLink.managedProperty().bind(manageMacsLink.visibleProperty());
        manageMacsLink.getStyleClass().add("manage-mac-action-link");
        manageMacsLink.setOnAction(event -> openManageMacsPopup());

        manageXtremeCredentialsLink.setVisible(false);
        manageXtremeCredentialsLink.setManaged(false);
        manageXtremeCredentialsLink.setOnAction(event -> openManageXtremeCredentialsPopup());
        xtremeUsernameContainer.setAlignment(Pos.CENTER_LEFT);

        pinToTopCheckBox.setManaged(false);
        pinToTopCheckBox.setVisible(false);
        resolveChainAndDeepRedirectsCheckBox.setManaged(false);
        resolveChainAndDeepRedirectsCheckBox.setVisible(false);
        webPlaybackProxyCheckBox.setManaged(false);
        webPlaybackProxyCheckBox.setVisible(false);
        pinToTopSwitch.selectedProperty().bindBidirectional(pinToTopCheckBox.selectedProperty());
        resolveChainAndDeepRedirectsSwitch.selectedProperty().bindBidirectional(resolveChainAndDeepRedirectsCheckBox.selectedProperty());
        webPlaybackProxySwitch.selectedProperty().bindBidirectional(webPlaybackProxyCheckBox.selectedProperty());
        pinToTopSwitchRow = createManageAccountSwitchRow("autoPinAccountOnTop", pinToTopSwitch);
        disableCachingSwitchRow = createManageAccountSwitchRow("manageAccountDisableCaching", disableCachingSwitch);
        resolveChainAndDeepRedirectsSwitchRow = createManageAccountSwitchRow("manageResolveChainAndDeepRedirects", resolveChainAndDeepRedirectsSwitch);
        webPlaybackProxySwitchRow = createManageAccountSwitchRow("manageWebPlaybackProxy", webPlaybackProxySwitch);
        parentalLockSwitchRow = createManageAccountSwitchRow("filterLockStateToggleLabel", parentalLockSwitch);

        pipeLabel.visibleProperty().bind(verifyMacsLink.visibleProperty());
        pipeLabel.managedProperty().bind(pipeLabel.visibleProperty());
        pipeLabel.getStyleClass().add("manage-mac-divider");
        manageMacsLink.visibleProperty().bind(verifyMacsLink.visibleProperty());

        HBox macAddressActions = new HBox(4, verifyMacsLink, pipeLabel, manageMacsLink);
        macAddressActions.getStyleClass().add("manage-mac-action-group");
        macAddressActions.setAlignment(Pos.CENTER_LEFT);
        macAddressActions.visibleProperty().bind(verifyMacsLink.visibleProperty());
        macAddressActions.managedProperty().bind(macAddressActions.visibleProperty());

        macAddressContainer = new FlowPane(6, 6, macAddress, macAddressActions);
        macAddressContainer.getStyleClass().add("manage-mac-action-row");
        macAddressContainer.setAlignment(Pos.CENTER_LEFT);
        macAddressContainer.setMinWidth(0);
        macAddressContainer.setMaxWidth(Double.MAX_VALUE);

        configureActionSection();

        addSubmitButtonClickHandler();
        addDeleteButtonClickHandler();
        addClearButtonClickHandler();
        addRefreshChannelsButtonClickHandler();
        addBrowserButton1ClickHandler();
        addParentalLockToggleHandler();

        // Initialize HTTP Method combo
        httpMethodCombo.getItems().addAll("GET", "POST");
        httpMethodCombo.setValue("GET");

        // Initialize Timezone combo with all available timezones
        timezoneCombo.getItems().addAll(java.time.ZoneId.getAvailableZoneIds().stream().sorted().toList());
        timezoneCombo.setValue(DEFAULT_TIMEZONE);

        accountTypePillBar.setItems(Arrays.asList(AccountType.values()));
        accountTypePillBar.selectedItemProperty().addListener((_, _, type) -> {
            if (syncingAccountTypeSelection || type == null || selectedAccountType == type) {
                return;
            }
            selectedAccountType = type;
            populateForm(type);
        });
        selectAccountType(STALKER_PORTAL);
    }

    private void populateForm(AccountType type) {
        formContainer.getChildren().clear();
        switch (type) {
            case STALKER_PORTAL:
                formContainer.getChildren().addAll(accountTypePillBar, name, url, macAddressContainer, macAddressList, serialNumber, deviceId1, deviceId2, signature, username, password, epg, httpMethodCombo, timezoneCombo, pinToTopSwitchRow, disableCachingSwitchRow, resolveChainAndDeepRedirectsSwitchRow, webPlaybackProxySwitchRow, parentalLockSwitchRow);
                break;
            case M3U8_LOCAL:
                formContainer.getChildren().addAll(accountTypePillBar, name, m3u8PathBrowserRow, epg, pinToTopSwitchRow, disableCachingSwitchRow, resolveChainAndDeepRedirectsSwitchRow, webPlaybackProxySwitchRow, parentalLockSwitchRow);
                break;
            case M3U8_URL:
                formContainer.getChildren().addAll(accountTypePillBar, name, m3u8Path, epg, pinToTopSwitchRow, disableCachingSwitchRow, resolveChainAndDeepRedirectsSwitchRow, webPlaybackProxySwitchRow, parentalLockSwitchRow);
                break;
            case XTREME_API:
                formContainer.getChildren().addAll(accountTypePillBar, name, url, xtremeUsernameContainer, password, epg, pinToTopSwitchRow, disableCachingSwitchRow, resolveChainAndDeepRedirectsSwitchRow, webPlaybackProxySwitchRow, parentalLockSwitchRow);
                break;
        }

        configureXtremeControls(type);
        boolean cacheSupported = CACHE_SUPPORTED.contains(type);
        ensureAccountInfoSectionVisibility(type);
        refreshChannelsButton.setManaged(cacheSupported);
        refreshChannelsButton.setVisible(cacheSupported);
        formContainer.getChildren().add(actionSection);
        Platform.runLater(() -> updateActionSectionLayout(actionSection.getWidth()));
    }

    private void selectAccountType(AccountType type) {
        AccountType safeType = type == null ? STALKER_PORTAL : type;
        selectedAccountType = safeType;
        if (accountTypePillBar.getSelectedItem() != safeType) {
            syncingAccountTypeSelection = true;
            try {
                accountTypePillBar.setSelectedItem(safeType);
            } finally {
                syncingAccountTypeSelection = false;
            }
        }
        populateForm(safeType);
    }

    private void configureActionSection() {
        actionSpacer = new Region();
        HBox.setHgrow(actionSpacer, Priority.ALWAYS);

        wideActionRow = new HBox(ACTION_BUTTON_GAP);
        wideActionRow.getStyleClass().add("manage-account-action-wide-row");
        wideActionRow.setAlignment(Pos.CENTER_LEFT);
        wideActionRow.setMinWidth(0);
        wideActionRow.setMaxWidth(Double.MAX_VALUE);

        wrappedActionPane = new FlowPane(ACTION_BUTTON_GAP, ACTION_BUTTON_GAP);
        wrappedActionPane.getStyleClass().add("manage-account-action-wrap");
        wrappedActionPane.setAlignment(Pos.CENTER_LEFT);
        wrappedActionPane.setMinWidth(0);
        wrappedActionPane.setMaxWidth(Double.MAX_VALUE);

        actionSection = new VBox();
        actionSection.getStyleClass().add("manage-account-action-row");
        actionSection.setMinWidth(0);
        actionSection.setMaxWidth(Double.MAX_VALUE);
        actionSection.widthProperty().addListener((_, _, width) -> updateActionSectionLayout(width.doubleValue()));
        showWideActionLayout();
    }

    private void updateActionSectionLayout(double width) {
        if (actionSection == null || width <= 0) {
            return;
        }
        if (width >= requiredWideActionWidth()) {
            showWideActionLayout();
        } else {
            showWrappedActionLayout();
        }
    }

    private double requiredWideActionWidth() {
        double buttonWidth = clearButton.getPrefWidth() + deleteButton.getPrefWidth();
        int visibleButtonCount = 2;
        if (refreshChannelsButton.isManaged()) {
            buttonWidth += refreshChannelsButton.getPrefWidth();
            visibleButtonCount++;
        }
        return buttonWidth + (ACTION_BUTTON_GAP * visibleButtonCount) + ACTION_ROW_EXTRA_SPACE;
    }

    private void showWideActionLayout() {
        if (!actionLayoutWrapped && actionSection.getChildren().contains(wideActionRow)) {
            return;
        }
        wrappedActionPane.getChildren().clear();
        wideActionRow.getChildren().setAll(refreshChannelsButton, clearButton, actionSpacer, deleteButton);
        actionSection.getChildren().setAll(wideActionRow);
        actionLayoutWrapped = false;
    }

    private void showWrappedActionLayout() {
        if (actionLayoutWrapped && actionSection.getChildren().contains(wrappedActionPane)) {
            return;
        }
        wideActionRow.getChildren().clear();
        wrappedActionPane.getChildren().setAll(refreshChannelsButton, clearButton, deleteButton);
        actionSection.getChildren().setAll(wrappedActionPane);
        actionLayoutWrapped = true;
    }

    public Button getHeaderSaveButton() {
        return saveButton;
    }

    private Node createManageAccountSwitchRow(String labelKey, SwitchToggle switchToggle) {
        Label label = new Label(I18n.tr(labelKey));
        label.getStyleClass().add("manage-account-switch-label");
        label.setMinWidth(0);
        label.setMaxWidth(Double.MAX_VALUE);
        label.setWrapText(true);

        HBox row = new HBox(12, label, switchToggle);
        row.getStyleClass().add("manage-account-switch-row");
        row.setAlignment(Pos.CENTER_LEFT);
        row.setMinWidth(0);
        row.setMaxWidth(Double.MAX_VALUE);
        HBox.setHgrow(label, Priority.ALWAYS);
        return row;
    }

    private void configureXtremeControls(AccountType type) {
        xtremeCredentialsHelper.configureForType(type);
    }

    private void openManageXtremeCredentialsPopup() {
        xtremeCredentialsHelper.openManagementPopup(resolveOwnerStage(), () -> saveAccount(false));
    }

    private void ensureAccountInfoSectionVisibility(AccountType type) {
        boolean showAccountInfo = type == STALKER_PORTAL && isNotBlank(accountId) && accountInfoPane.hasSummary();
        if (!showAccountInfo) {
            formContainer.getChildren().remove(accountInfoPane);
            accountInfoPane.setManaged(false);
            accountInfoPane.setVisible(false);
            return;
        }
        accountInfoPane.setManaged(true);
        accountInfoPane.setVisible(true);
        if (!formContainer.getChildren().contains(accountInfoPane)) {
            int actionIndex = actionSection != null ? formContainer.getChildren().indexOf(actionSection) : -1;
            if (actionIndex < 0) {
                formContainer.getChildren().add(accountInfoPane);
            } else {
                formContainer.getChildren().add(actionIndex, accountInfoPane);
            }
        }
    }

    private void openManageMacsPopup() {
        String currentMacs = macAddressList.getText();
        List<String> macList = new ArrayList<>();
        if (isNotBlank(currentMacs)) {
            macList.addAll(Arrays.stream(currentMacs.replace(SPACE, "").split(",")).toList());
        }

        String currentDefault = macAddress.getValue();

        Account baseAccount = getAccountFromForm();
        MacAddressManagementPopup popup = new MacAddressManagementPopup(resolveOwnerStage(), baseAccount, macList, currentDefault, (newMacs, newDefault) -> {
            String newMacsStr = String.join(", ", newMacs);
            macAddressList.setText(newMacsStr);

            Platform.runLater(() -> {
                if (newDefault != null && macAddress.getItems().contains(newDefault)) {
                    macAddress.setValue(newDefault);
                }
                saveAccount(false);
            });
        });
        popup.show();
    }

    private void verifyMacAddresses() {
        List<String> macList = parseMacAddressesForVerification();
        if (macList.isEmpty()) {
            showErrorAlert(I18n.tr("autoNoMACAddressesToVerify"));
            return;
        }

        ProgressDialog progressDialog = new ProgressDialog(resolveOwnerStage());
        progressDialog.setDefaultMacAddress(macAddress.getValue());
        configureVerificationDialog(progressDialog);
        progressDialog.show();

        AtomicBoolean stopRequested = new AtomicBoolean(false);

        Task<List<String>> task = new Task<>() {
            @Override
            protected List<String> call() throws Exception {
                List<String> invalidMacs = new ArrayList<>();
                int total = macList.size();
                progressDialog.setTotal(total);
                Account accountToVerify = service.getById(accountId);

                for (int i = 0; i < total; i++) {
                    if (shouldStopVerification(stopRequested)) break;
                    String mac = macList.get(i);
                    boolean isValid = verifySingleMac(progressDialog, accountToVerify, mac, i, total);
                    if (!isValid) {
                        invalidMacs.add(mac);
                    }
                    if (i < total - 1) {
                        pauseBetweenMacChecks(progressDialog, stopRequested);
                    }
                }
                return invalidMacs;
            }
        };

        progressDialog.setOnClose(task::cancel);
        progressDialog.setOnStop(() -> stopRequested.set(true));

        task.setOnSucceeded(e -> {
            List<String> invalidMacs = task.getValue();
            handleVerificationResults(progressDialog, macList, invalidMacs, stopRequested.get());
            progressDialog.markCompleted();
        });

        task.setOnFailed(e -> {
            progressDialog.addProgressText(I18n.tr("autoVerificationFailed", task.getException().getMessage()));
            showErrorAlert(I18n.tr("autoVerificationFailed", task.getException().getMessage()));
            progressDialog.markCompleted();
        });

        task.setOnCancelled(e -> {
            progressDialog.addProgressText(I18n.tr("autoVerificationCancelled"));
            showMessageAlert(I18n.tr("autoVerificationCancelled"));
            progressDialog.markCompleted();
        });

        // Daemon: this task performs a network handshake per MAC address and can run for
        // minutes, so a non-daemon thread here would keep the JVM alive after the window closes.
        startTaskThread(task, "account-mac-verification");
    }

    private void configureVerificationDialog(ProgressDialog progressDialog) {
        progressDialog.setOnSetDefaultMac(selectedMac -> setVerificationDefault(progressDialog, selectedMac));
        progressDialog.setOnDeleteMac(selectedMac -> deleteVerificationMac(progressDialog, selectedMac));
    }

    private void setVerificationDefault(ProgressDialog progressDialog, String selectedMac) {
        if (!macAddress.getItems().contains(selectedMac)) macAddress.getItems().add(selectedMac);
        macAddress.setValue(selectedMac);
        progressDialog.updateDefaultMacAddress(selectedMac);
        saveAccount(false);
    }

    private void deleteVerificationMac(ProgressDialog progressDialog, String selectedMac) {
        if (!showConfirmationAlert(I18n.tr("macHoverConfirmDelete", selectedMac))) return;
        String current = macAddressList.getText();
        if (isNotBlank(current)) {
            List<String> macs = new ArrayList<>(Arrays.stream(current.replace(SPACE, "").split(","))
                    .filter(value -> !isBlank(value)).toList());
            if (macs.removeIf(mac -> mac.equalsIgnoreCase(selectedMac))) updateVerificationMacList(macs);
        }
        progressDialog.removeVerificationCard(selectedMac);
        progressDialog.requestDirectStop();
    }

    private void updateVerificationMacList(List<String> macs) {
        String previousDefault = macAddress.getValue();
        String newMacs = String.join(", ", macs);
        macAddressList.setText(newMacs);
        if (macs.isEmpty()) {
            macAddress.getItems().clear();
            macAddress.setValue(null);
        } else {
            macAddress.getItems().setAll(macs);
            if (!MacAddressVerificationUtils.containsAddress(macs, previousDefault)) {
                macAddress.setValue(macs.getFirst());
            } else {
                macAddress.setValue(previousDefault);
            }
        }
        saveAccount(false);
    }

    private void startTaskThread(Task<?> task, String name) {
        Thread thread = new Thread(task, name);
        thread.setDaemon(true);
        thread.start();
    }

    private List<String> parseMacAddressesForVerification() {
        String macs = macAddressList.getText();
        if (isBlank(macs)) {
            return List.of();
        }
        return new ArrayList<>(Arrays.stream(macs.replace(SPACE, "").split(","))
                .filter(value -> !isBlank(value))
                .toList());
    }

    private boolean shouldStopVerification(AtomicBoolean stopRequested) {
        return Thread.currentThread().isInterrupted() || stopRequested.get();
    }

    private boolean verifySingleMac(ProgressDialog progressDialog, Account accountToVerify, String mac, int index, int total) {
        appendVerificationSectionHeader(progressDialog, mac, index, total);
        boolean isValid = cacheService.verifyMacAddress(accountToVerify, mac);
        progressDialog.addResult(isValid);
        progressDialog.addProgressText("  " + I18n.tr(isValid ? "manageResultValid" : "manageResultInvalid"));
        AccountInfo info = HandshakeService.getInstance().fetchAccountInfo(AccountCopyUtil.copyForMac(accountToVerify, mac));
        String expiry = info != null ? AccountInfoUiUtil.formatDate(info.getExpireDate()) : "";
        if (isBlank(expiry)) {
            expiry = "Unknown";
        }
        String status = info != null && info.getAccountStatus() != null ? info.getAccountStatus().toDisplay() : "unknown";
        progressDialog.addProgressText("  " + I18n.tr("manageAccountInfoExpireDate") + ": " + expiry);
        progressDialog.addProgressText("  " + I18n.tr("manageAccountInfoStatus") + ": " + status);
        return isValid;
    }

    private void appendVerificationSectionHeader(ProgressDialog progressDialog, String mac, int index, int total) {
        progressDialog.addVerificationHeader(mac, index, total);
    }

    private void pauseBetweenMacChecks(ProgressDialog progressDialog, AtomicBoolean stopRequested) throws InterruptedException {
        long delayMillis = progressDialog.getSelectedDelayMillis();
        int totalSeconds = (int) (delayMillis / 1000);
        for (int seconds = totalSeconds; seconds > 0; seconds--) {
            if (shouldStopVerification(stopRequested)) {
                break;
            }
            progressDialog.setPauseStatus(seconds, totalSeconds);
            Thread.sleep(1000);
        }
        progressDialog.setPauseStatus(0, 0);
    }

    private void handleVerificationResults(ProgressDialog progressDialog, List<String> allMacs, List<String> invalidMacs, boolean wasStopped) {
        if (invalidMacs.isEmpty()) {
            if (!wasStopped) {
                progressDialog.addProgressText(I18n.tr("autoAllMACAddressesAreValid"));
            }
            return;
        }

        if (!wasStopped && invalidMacs.size() == allMacs.size()) {
            ButtonType result = showDialog(I18n.tr("manageNoValidMacAddressesFoundDeleteAccount"));
            if (result == ButtonType.YES) {
                deleteAccount(name.getText(), accountId);
            }
            return;
        }

        String invalidMacsStr = String.join(", ", invalidMacs);
        StringBuilder message = new StringBuilder(I18n.tr("manageFoundInvalidMacAddresses", invalidMacsStr)).append("\n");

        String currentDefault = macAddress.getValue() != null ? macAddress.getValue() : "";
        boolean defaultIsInvalid = MacAddressVerificationUtils.containsInvalidAddress(invalidMacs, currentDefault);

        if (defaultIsInvalid) {
            message.append("\n").append(I18n.tr("manageDefaultMacAddressInvalidAndWillBeRemoved")).append("\n");
        }

        message.append("\n").append(I18n.tr("manageDeleteInvalidMacAddressesQuestion"));
        ButtonType result = showDialog(message.toString());
        if (result == ButtonType.YES) {
            List<String> validMacs = MacAddressVerificationUtils.removeInvalidAddresses(allMacs, invalidMacs);
            updateVerificationMacList(validMacs);
            invalidMacs.forEach(progressDialog::removeVerificationCard);
        }
    }

    private void setupMacAddressByList(String newVal) {
        if (isBlank(newVal)) {
            macAddress.getItems().clear();
            macAddress.setValue(null);
            return;
        }
        macAddress.getItems().clear();
        List<String> items = new ArrayList<>(Arrays.stream(newVal.replace(SPACE, "").split(",")).toList());
        items.sort(null);
        macAddress.getItems().addAll(items);
        if (!MacAddressVerificationUtils.containsAddress(items, macAddress.getValue())) {
            macAddress.setValue(newVal.split(",")[0].trim());
        } else {
            macAddress.setValue(macAddress.getValue());
        }
    }

    private void addBrowserButton1ClickHandler() {
        browserButtonM3u8Path.setOnAction(_ -> {
            File file = fileChooser.showOpenDialog(RootApplication.getPrimaryStage());
            m3u8Path.setText(file.getAbsolutePath());
        });
    }

    private void addClearButtonClickHandler() {
        clearButton.setOnAction(event -> {
            ButtonType result = showDialog(I18n.tr("manageClearAllCachedDataForThisAccount"));
            if (result == ButtonType.YES) {
                cacheService.clearCache(getAccountFromForm());
                showMessageAlert(I18n.tr("autoCacheCleared"));
            }
        });
    }

    private void addParentalLockToggleHandler() {
        parentalLockSwitch.selectedProperty().addListener((observable, oldVal, newVal) -> {
            // If disabling parental lock (newVal == false) and a password is configured,
            // require the parental password before allowing the change.
            if (oldVal.booleanValue() && !newVal.booleanValue()) {
                boolean allowed = FilterLockDialogs.ensureUnlocked(this, "filterLockUnlockManageFiltersReason");
                if (!allowed) {
                    // revert switch
                    Platform.runLater(() -> parentalLockSwitch.setSelected(true));
                }
            }
        });
    }

    private void addRefreshChannelsButtonClickHandler() {
        refreshChannelsButton.setOnAction(event -> {
            Account account = getAccountFromForm();
            if (account == null || isBlank(account.getDbId())) {
                showErrorAlert(I18n.tr("autoPleaseSaveTheAccountBeforeReloadingTheCache"));
                return;
            }
            ReloadCachePopup.showPopup(resolveOwnerStage(), List.of(account), this::notifyAccountsChanged,
                    this::refreshAfterCacheReload);
        });
    }

    private void refreshAfterCacheReload() {
        if (isNotBlank(accountId)) {
            accountInfoPane.apply(accountInfoService.getByAccountId(accountId));
        }
        notifyAccountsChanged();
    }

    private void notifyAccountsChanged() {
        if (onSaveCallback != null) {
            onSaveCallback.call(null);
        }
    }

    private Stage resolveOwnerStage() {
        if (getScene() != null && getScene().getWindow() instanceof Stage stage) {
            return stage;
        }
        return RootApplication.getPrimaryStage();
    }

    public void clearAll() {
        Arrays.stream(new UIptvText[]{name, username, password, url, serialNumber, deviceId1, deviceId2, signature, m3u8Path, epg}).forEach(TextInputControl::clear);
        xtremeCredentialsHelper.reset();
        macAddressList.clear();
        macAddress.getItems().clear();
        macAddress.setValue(null);
        macAddress.setPromptText(I18n.tr(PRIMARY_MAC_ADDRESS_HINT_KEY));
        selectAccountType(STALKER_PORTAL);
        pinToTopCheckBox.setSelected(false);
        resolveChainAndDeepRedirectsCheckBox.setSelected(false);
        webPlaybackProxyCheckBox.setSelected(false);
        disableCachingSwitch.setSelected(false);
        httpMethodCombo.setValue("GET");
        timezoneCombo.setValue(DEFAULT_TIMEZONE);
        verifyMacsLink.setVisible(false);
        accountId = null;
        originalAccountName = null;
        accountInfoPane.clear();
        ensureAccountInfoSectionVisibility(selectedAccountType);
        updateButtonState();
    }

    private void updateButtonState() {
        boolean accountLoaded = isNotBlank(accountId);
        clearButton.setDisable(!accountLoaded);
        deleteButton.setDisable(!accountLoaded);
        refreshChannelsButton.setDisable(!accountLoaded);
    }

    private Account getAccountFromForm() {
        AccountType resolvedType = selectedAccountType == null ? STALKER_PORTAL : selectedAccountType;
        String resolvedUsername = username.getText();
        if (resolvedType == AccountType.XTREME_API) {
            String xtremeSelectedUsername = xtremeUsername.getValue();
            if (isNotBlank(xtremeSelectedUsername)) {
                resolvedUsername = xtremeSelectedUsername;
            }
        }
        String resolvedM3u8Path = resolvedType == AccountType.XTREME_API ? "" : m3u8Path.getText();
        Account account = new Account(name.getText(), resolvedUsername, password.getText(), url.getText(),
                macAddress.getValue() != null ? macAddress.getValue() : "", macAddressList.getText(), serialNumber.getText(), deviceId1.getText(), deviceId2.getText(), signature.getText(),
                resolvedType, epg.getText(), resolvedM3u8Path, pinToTopCheckBox.isSelected());
        if (accountId != null) {
            account.setDbId(accountId);
        }
        account.setResolveChainAndDeepRedirects(resolveChainAndDeepRedirectsCheckBox.isSelected());
        account.setWebPlaybackProxy(webPlaybackProxyCheckBox.isSelected());
        account.setHttpMethod(httpMethodCombo.getValue() != null ? httpMethodCombo.getValue() : "GET");
        account.setTimezone(timezoneCombo.getValue() != null ? timezoneCombo.getValue() : DEFAULT_TIMEZONE);
        account.setParentalLock(parentalLockSwitch.isSelected());
        account.setCacheEnabled(!disableCachingSwitch.isSelected());
        return account;
    }

    private void saveAccount(boolean isFullSave) {
        if (saveButton.isDisable()) {
            return;
        }

        try {
            if (isBlank(name.getText())) {
                showErrorAlert(I18n.tr("autoNameCannotBeEmpty"));
                return;
            }

            if (!confirmAccountRenameIfNeeded()) {
                return;
            }

            saveButton.setDisable(true);

            Account account = getAccountFromForm();
            xtremeCredentialsHelper.applyToAccount(account);
            service.save(account);

            if (isFullSave) {
                // Keep the current account displayed instead of clearing
                // Refresh the account data to show updated values
                Account refreshedAccount = service.getByName(account.getAccountName());
                if (refreshedAccount == null || isBlank(refreshedAccount.getDbId())) {
                    throw new IllegalStateException("Account save could not be confirmed from the database");
                }
                editAccount(refreshedAccount);
                if (onSaveCallback != null) {
                    onSaveCallback.call(null);
                }
                showSaveSuccessAnimation();
            } else {
                refreshTrackedAccountIdentity(account);
                saveButton.setDisable(false);
            }
        } catch (Exception _) {
            showErrorAlert(I18n.tr("autoFailedToSaveAccountPleaseTryAgain"));
            saveButton.setDisable(false);
        }
    }

    private boolean confirmAccountRenameIfNeeded() {
        if (!isExistingAccountRename()) {
            return true;
        }
        ButtonType result = showDialog(I18n.tr("manageAccountRenameCreatesNewAccountConfirm", originalAccountName, name.getText()));
        return result == ButtonType.YES;
    }

    private boolean isExistingAccountRename() {
        return isNotBlank(accountId)
                && isNotBlank(originalAccountName)
                && isNotBlank(name.getText())
                && !Objects.equals(originalAccountName, name.getText());
    }

    private void refreshTrackedAccountIdentity(Account account) {
        Account refreshedAccount = service.getByName(account.getAccountName());
        if (refreshedAccount == null) {
            return;
        }
        accountId = refreshedAccount.getDbId();
        originalAccountName = refreshedAccount.getAccountName();
        updateButtonState();
    }

    private void showSaveSuccessAnimation() {
        String originalText = saveButton.getText();
        saveButton.setText("✅");

        if (saveSuccessTimeline != null) {
            saveSuccessTimeline.stop();
        }

        // Reset button after 1 second
        saveSuccessTimeline = new Timeline(new KeyFrame(
                Duration.seconds(1),
                event -> {
                    saveButton.setText(originalText);
                    saveButton.setDisable(false);
                }
        ));
        saveSuccessTimeline.setCycleCount(1);
        saveSuccessTimeline.setOnFinished(event -> {
            saveButton.setText(originalText);
            saveButton.setDisable(false);
        });
        saveSuccessTimeline.play();
    }

    private void addSubmitButtonClickHandler() {
        saveButton.setOnAction(_ -> saveAccount(true));
    }

    private void addDeleteButtonClickHandler() {
        deleteButton.setOnAction(_ -> deleteAccount(name.getText(), accountId));
    }

    private void deleteAccount(String name, String accountId) {
        if (isBlank(name) || isBlank(accountId)) {
            return;
        }
        ButtonType result = showDialog(I18n.tr("manageDeleteThisAccount", name));
        if (result == ButtonType.YES) {
            Task<Void> task = new Task<>() {
                @Override
                protected Void call() throws Exception {
                    service.delete(accountId);
                    return null;
                }
            };

            task.setOnSucceeded(event -> {
                onSaveCallback.call(null);
                clearAll();
            });

            task.setOnFailed(event -> showErrorAlert(I18n.tr("autoFailed")));

            startTaskThread(task, "account-bulk-operation");
        }
    }

    public void deleteAccount(Account account) {
        if (account == null) return;
        deleteAccount(account.getAccountName(), account.getDbId());
    }

    public void editAccount(Account account) {
        accountId = account.getDbId();
        originalAccountName = account.getAccountName();
        name.setText(account.getAccountName());
        username.setText(account.getUsername());
        password.setText(account.getPassword());
        url.setText(account.getUrl());
        macAddressList.setText(account.getMacAddressList());
        if (account.getType() == STALKER_PORTAL) {
            setupMacAddressByList(account.getMacAddressList());
            verifyMacsLink.setVisible(true);
        }
        macAddress.setValue(account.getMacAddress());
        serialNumber.setText(account.getSerialNumber());
        deviceId1.setText(account.getDeviceId1());
        deviceId2.setText(account.getDeviceId2());
        signature.setText(account.getSignature());
        epg.setText(account.getEpg());
        m3u8Path.setText(account.getM3u8Path());
        pinToTopCheckBox.setSelected(account.isPinToTop());
        disableCachingSwitch.setSelected(!account.isCacheEnabled());
        resolveChainAndDeepRedirectsCheckBox.setSelected(account.isResolveChainAndDeepRedirects());
        webPlaybackProxyCheckBox.setSelected(account.isWebPlaybackProxy());
        parentalLockSwitch.setSelected(account.isParentalLock());
        httpMethodCombo.setValue(isNotBlank(account.getHttpMethod()) ? account.getHttpMethod() : "GET");
        timezoneCombo.setValue(isNotBlank(account.getTimezone()) ? account.getTimezone() : DEFAULT_TIMEZONE);
        selectAccountType(account.getType());
        if (account.getType() == AccountType.XTREME_API
                && isBlank(account.getUrl())
                && isNotBlank(account.getM3u8Path())) {
            // Older Xtreme form versions showed the M3U8 path field in place of the portal URL.
            // Recover that value when editing those accounts so saving them migrates it correctly.
            url.setText(account.getM3u8Path());
        }
        if (account.getType() == AccountType.XTREME_API) {
            Platform.runLater(() -> xtremeCredentialsHelper.loadFromAccount(account));
        }
        accountInfoPane.apply(accountInfoService.getByAccountId(accountId));
        ensureAccountInfoSectionVisibility(account.getType());
        updateButtonState();
    }
}
