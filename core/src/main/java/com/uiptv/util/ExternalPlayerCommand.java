package com.uiptv.util;

import java.nio.file.Files;
import java.nio.file.InvalidPathException;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** A parsed external-player command with the media URL kept as one final argument. */
public record ExternalPlayerCommand(List<String> arguments) {
    private static final Pattern URI_SCHEME = Pattern.compile("^([A-Za-z][A-Za-z0-9+.-]*):");
    private static final Pattern CONTROL_CHARACTER = Pattern.compile("[\\x00-\\x1f\\x7f]");

    public ExternalPlayerCommand {
        arguments = List.copyOf(arguments);
        if (arguments.isEmpty()) {
            throw new IllegalArgumentException("Player command cannot be empty");
        }
    }

    public static ExternalPlayerCommand forPlayback(String configuredCommand, String mediaUrl) {
        List<String> command = parseConfiguredCommand(configuredCommand);
        validateMediaUrl(mediaUrl);
        List<String> args = new ArrayList<>(command.size() + 2);
        args.addAll(command);
        if (supportsEndOfOptions(command.getFirst())) {
            args.add("--");
        }
        args.add(mediaUrl);
        return new ExternalPlayerCommand(args);
    }

    public static boolean isMpv(String configuredCommand) {
        try {
            return isMpvExecutable(parseConfiguredCommand(configuredCommand).getFirst());
        } catch (IllegalArgumentException | java.util.NoSuchElementException _) {
            return false;
        }
    }

    private static List<String> parseConfiguredCommand(String configuredCommand) {
        if (configuredCommand != null) {
            String path = configuredCommand.trim();
            // The file chooser stores executable paths verbatim, including spaces.
            try {
                if (path.chars().anyMatch(Character::isWhitespace) && Files.isRegularFile(Path.of(path))) {
                    return List.of(path);
                }
                if ("mpv.app".equals(executableName(path))) {
                    Path bundleExecutable = Path.of(path, "Contents", "MacOS", "mpv");
                    if (Files.isRegularFile(bundleExecutable)) {
                        return List.of(bundleExecutable.toString());
                    }
                }
            } catch (InvalidPathException _) {
                // Commands with options are parsed below.
            }
        }
        return CmdLineRunner.parse(configuredCommand);
    }

    private static void validateMediaUrl(String mediaUrl) {
        if (mediaUrl == null || mediaUrl.isBlank() || CONTROL_CHARACTER.matcher(mediaUrl).find()) {
            throw new IllegalArgumentException("Media URL is missing or invalid");
        }
        Matcher matcher = URI_SCHEME.matcher(mediaUrl);
        if (!matcher.find()) {
            throw new IllegalArgumentException("Media URL scheme is not supported");
        }
        String scheme = matcher.group(1).toLowerCase(Locale.ROOT);
        if (!List.of("http", "https", "rtsp", "rtsps", "rtmp", "rtmps", "udp", "rtp", "mms", "mmsh", "ftp", "file", "srt")
                .contains(scheme)) {
            throw new IllegalArgumentException("Media URL scheme is not supported");
        }
    }

    private static boolean supportsEndOfOptions(String executable) {
        String name = executableName(executable);
        return isMpvExecutable(executable) || name.equals("vlc") || name.equals("vlc.exe")
                || name.equals("cvlc") || name.equals("cvlc.exe");
    }

    private static boolean isMpvExecutable(String executable) {
        String name = executableName(executable);
        return name.equals("mpv") || name.equals("mpv.exe");
    }

    private static String executableName(String executable) {
        String normalized = executable.replace('\\', '/');
        return normalized.substring(normalized.lastIndexOf('/') + 1).toLowerCase(Locale.ROOT);
    }
}
