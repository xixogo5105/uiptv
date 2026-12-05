package com.uiptv.player;

import org.json.JSONObject;

import java.io.IOException;

/** Keeps programme details separate from MPV's transient playback messages. */
final class MpvGuideOverlay {
    private static final int GUIDE_ID = 1;
    private String displayed = "";
    private long lastDismissalId;
    private boolean suppressHoverUntilExit;

    void update(MpvJsonConnection connection, ExternalMpvPlayer.Guide guide) throws IOException, InterruptedException {
        if (guide.dismissalId() != lastDismissalId) {
            lastDismissalId = guide.dismissalId();
            suppressHoverUntilExit = true;
        }
        boolean forced = guide.pinned() || System.nanoTime() < guide.previewUntil();
        boolean hovering = false;
        if (!forced) {
            hovering = hoveringTitleArea(connection);
            if (!hovering) suppressHoverUntilExit = false;
        }
        boolean show = !guide.text().isBlank() && (forced || (hovering && !suppressHoverUntilExit));
        String wanted = show ? guide.text() : "";
        if (wanted.equals(displayed)) return;
        if (wanted.isEmpty()) {
            clear(connection);
            return;
        }
        JSONObject escaped = connection.command("raw", "escape-ass", wanted);
        if (!"success".equals(escaped.optString("error"))) return;
        String text = "{\\an7\\pos(24,64)\\fs24\\bord2\\shad1}"
                + escaped.getString("data").replace("\n", "\\N");
        JSONObject result = connection.command("raw", "osd-overlay", GUIDE_ID, "ass-events", text);
        if ("success".equals(result.optString("error"))) displayed = wanted;
    }

    void clear(MpvJsonConnection connection) throws IOException, InterruptedException {
        if (displayed.isEmpty()) return;
        JSONObject result = connection.command("osd-overlay", GUIDE_ID, "none", "");
        if ("success".equals(result.optString("error"))) displayed = "";
    }

    private boolean hoveringTitleArea(MpvJsonConnection connection) throws IOException, InterruptedException {
        JSONObject mouse = connection.command("get_property", "mouse-pos").optJSONObject("data");
        if (mouse == null || !mouse.optBoolean("hover")) return false;
        double height = connection.command("get_property", "osd-height").optDouble("data");
        return inTitleArea(mouse.optDouble("y"), height);
    }

    static boolean inTitleArea(double y, double height) {
        return height > 0 && y >= 0 && y <= height && (y <= height * 0.12 || y >= height * 0.82);
    }
}
