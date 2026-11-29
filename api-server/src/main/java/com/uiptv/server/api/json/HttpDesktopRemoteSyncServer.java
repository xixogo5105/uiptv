package com.uiptv.server.api.json;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpHandler;
import com.uiptv.service.remotesync.RemoteSyncApprovalRequest;
import com.uiptv.service.remotesync.RemoteSyncClientService;
import com.uiptv.service.remotesync.RemoteSyncNotifier;
import com.uiptv.service.remotesync.RemoteSyncOptions;
import com.uiptv.service.remotesync.RemoteSyncSessionService;
import com.uiptv.service.remotesync.RemoteSyncStatus;
import com.uiptv.service.AppDataRefreshService;
import com.uiptv.service.ConfigurationService;
import com.uiptv.util.I18n;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.IOException;
import java.util.concurrent.ConcurrentHashMap;
import java.util.function.Consumer;

import static com.uiptv.util.ServerUtils.getParam;
import static com.uiptv.util.ServerUtils.readRequestBodyText;
import static com.uiptv.util.ServerUtils.writeJsonResponse;

public final class HttpDesktopRemoteSyncServer implements HttpHandler {
    private static final HttpDesktopRemoteSyncServer INSTANCE = new HttpDesktopRemoteSyncServer();
    private final ConcurrentHashMap<String, PendingApproval> approvals = new ConcurrentHashMap<>();
    private final RemoteSyncClientService client = new RemoteSyncClientService();
    private volatile Operation operation;
    private volatile JSONObject notification = new JSONObject();
    private long notificationSequence;

    private HttpDesktopRemoteSyncServer() {
    }

    public static HttpDesktopRemoteSyncServer getInstance() {
        return INSTANCE;
    }

    public void enableFlutterApprovals() {
        var sessions = RemoteSyncSessionService.getInstance();
        sessions.setApprovalPrompt((request, decision) -> approvals.put(
                request.sessionId(), new PendingApproval(request, decision)));
        sessions.setNotifier(new RemoteSyncNotifier() {
            @Override
            public void showInfo(String message) {
                notifyFlutter(message, true);
            }

            @Override
            public void showError(String message) {
                notifyFlutter(message, false);
            }
        });
    }

    private synchronized void notifyFlutter(String message, boolean success) {
        notification = new JSONObject().put("sequence", ++notificationSequence)
                .put("message", message).put("success", success);
    }

    @Override
    public void handle(HttpExchange exchange) throws IOException {
        try {
            switch (exchange.getRequestMethod()) {
                case "GET" -> read(exchange);
                case "POST" -> mutate(exchange, new JSONObject(readRequestBodyText(exchange)));
                default -> {
                    exchange.getResponseHeaders().set("Allow", "GET,POST");
                    error(exchange, 405, "Method not allowed");
                }
            }
        } catch (com.uiptv.util.ServerUtils.RequestBodyTooLargeException _) {
            error(exchange, 413, "Request body is too large");
        } catch (IllegalArgumentException | JSONException invalid) {
            error(exchange, 400, invalid.getMessage());
        }
    }

    private void read(HttpExchange exchange) throws IOException {
        if ("incoming".equals(getParam(exchange, "view"))) {
            var sessions = RemoteSyncSessionService.getInstance();
            approvals.keySet().removeIf(id -> {
                try {
                    return sessions.getSessionState(id).status() != RemoteSyncStatus.PENDING_APPROVAL;
                } catch (IllegalArgumentException expired) {
                    return true;
                }
            });
            var pending = approvals.values().stream().findFirst();
            JSONObject response = new JSONObject().put("notification", notification);
            pending.ifPresent(item -> response.put("approval", approvalJson(item.request())));
            writeJsonResponse(exchange, 200, response.toString());
            return;
        }
        Operation current = operation;
        writeJsonResponse(exchange, 200, current == null ? "{}" : current.state.toString());
    }

    private JSONObject approvalJson(RemoteSyncApprovalRequest request) {
        String direction = I18n.tr(request.direction().uploadsToRemote()
                ? "remoteSyncDirectionExportToRemote" : "remoteSyncDirectionImportFromRemote");
        return new JSONObject().put("sessionId", request.sessionId())
                .put("message", I18n.tr("remoteSyncApprovalMessage", direction, request.requesterName(),
                        request.requesterAddress(), request.verificationCode(),
                        yesNo(request.options().syncConfiguration()), yesNo(request.options().syncExternalPlayerPaths())));
    }

    private String yesNo(boolean value) {
        return I18n.tr(value ? "remoteSyncOptionYes" : "remoteSyncOptionNo");
    }

    private void mutate(HttpExchange exchange, JSONObject body) throws IOException {
        String action = body.getString("action");
        if ("decision".equals(action)) {
            boolean approved = body.getBoolean("approved");
            PendingApproval pending = approvals.remove(body.getString("sessionId"));
            if (pending == null) {
                error(exchange, 404, "Approval request is no longer pending");
                return;
            }
            Thread.startVirtualThread(() -> pending.decision().accept(approved));
            writeJsonResponse(exchange, 200, "{}");
            return;
        }
        String host = body.getString("host").strip();
        int port = body.getInt("port");
        if (!host.matches("(?i)(https?://)?[a-z0-9][a-z0-9.-]*") || port < 1 || port > 65535) {
            throw new IllegalArgumentException("A valid remote host and port are required");
        }
        if ("check".equals(action)) {
            try {
                client.checkConnection(host, port);
                writeJsonResponse(exchange, 200, "{}");
            } catch (IOException failed) {
                error(exchange, 502, failed.getMessage());
            }
            return;
        }
        if (!"import".equals(action) && !"export".equals(action)) {
            throw new IllegalArgumentException("Invalid remote sync action");
        }
        var options = new RemoteSyncOptions(body.optBoolean("syncConfiguration"),
                body.optBoolean("syncConfiguration") && body.optBoolean("syncExternalPlayerPaths"));
        Operation started = start(host, port, options, "import".equals(action));
        if (started == null) {
            error(exchange, 409, "A remote sync operation is already running");
            return;
        }
        writeJsonResponse(exchange, 202, started.state.toString());
    }

    private synchronized Operation start(String host, int port, RemoteSyncOptions options, boolean importing) {
        if (operation != null && !operation.state.optBoolean("done")) return null;
        Operation next = new Operation();
        operation = next;
        Thread.startVirtualThread(() -> {
            try {
                var result = importing
                        ? client.importFromRemote(host, port, options, next::progress)
                        : client.exportToRemote(host, port, options, next::progress);
                if (importing) {
                    AppDataRefreshService.getInstance().refreshAfterDatabaseChange();
                    var configuration = ConfigurationService.getInstance().read();
                    if (configuration != null) I18n.setLocale(configuration.getLanguageLocale());
                }
                next.state = new JSONObject().put("done", true).put("success", true)
                        .put("message", result.message());
            } catch (Exception failed) {
                next.state = new JSONObject().put("done", true).put("success", false)
                        .put("message", failed.getMessage());
            }
        });
        return next;
    }

    private static void error(HttpExchange exchange, int status, String message) throws IOException {
        writeJsonResponse(exchange, status, new JSONObject().put("error", message == null ? "" : message).toString());
    }

    private record PendingApproval(RemoteSyncApprovalRequest request, Consumer<Boolean> decision) {
    }

    private static final class Operation {
        private volatile JSONObject state = new JSONObject().put("step", "CONNECTING");

        private void progress(com.uiptv.service.remotesync.RemoteSyncProgressStep step, String detail) {
            state = new JSONObject().put("step", step.name()).put("detail", detail);
        }
    }
}
