package com.uiptv.util;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Map;

/**
 * Utility class to run command line commands.
 */
public final class CmdLineRunner {

    private static final Logger log = LoggerFactory.getLogger(CmdLineRunner.class);

    public static class CmdLineException extends Exception {

        public CmdLineException(String message, Throwable cause) {
            super(message, cause);
        }

    }

    public void exec(String cmd) throws CmdLineException {
        this.exec(CmdLineRunner.parse(cmd), Collections.emptyMap());
    }

    public void exec(String cmd, Map<String, String> env) throws CmdLineException {
        this.exec(CmdLineRunner.parse(cmd), env);
    }

    public void exec(List<String> cmd, Map<String, String> env) throws CmdLineException {
        try {
            ProcessBuilder processBuilder = createProcessBuilder(cmd, env);
            log.debug("Launching external player process");
            Process process = processBuilder.start();
            closeChildInput(process);
        } catch (Exception e) {
            throw new CmdLineException("error executing external player process", e);
        }
    }

    static ProcessBuilder createProcessBuilder(List<String> cmd, Map<String, String> env) {
        ProcessBuilder processBuilder = new ProcessBuilder(cmd);
        if (env != null) {
            processBuilder.environment().putAll(env);
        }
        processBuilder.redirectOutput(ProcessBuilder.Redirect.DISCARD);
        processBuilder.redirectError(ProcessBuilder.Redirect.DISCARD);
        return processBuilder;
    }

    private static void closeChildInput(Process process) {
        try {
            process.getOutputStream().close();
        } catch (IOException e) {
            log.debug("Unable to close child process stdin", e);
        }
    }

    static List<String> parse(String cmd) {
        if (StringUtils.isBlank(cmd)) {
            throw new IllegalArgumentException("Command cannot be null or empty");
        }
        List<String> result = new ArrayList<>();
        StringBuilder token = new StringBuilder();
        char quote = 0;
        boolean tokenStarted = false;
        for (int i = 0; i < cmd.length(); i++) {
            char current = cmd.charAt(i);
            if (quote == 0 && Character.isWhitespace(current)) {
                if (tokenStarted) {
                    result.add(token.toString());
                    token.setLength(0);
                    tokenStarted = false;
                }
                continue;
            }
            if (current == '\\' && i + 1 < cmd.length()) {
                char next = cmd.charAt(i + 1);
                if (next == quote || quote == 0 && (next == '\'' || next == '"')) {
                    token.append(next);
                    i++;
                    tokenStarted = true;
                    continue;
                }
            }
            if (current == '\'' || current == '"') {
                if (quote == 0) {
                    quote = current;
                    tokenStarted = true;
                    continue;
                }
                if (quote == current) {
                    quote = 0;
                    tokenStarted = true;
                    continue;
                }
            }
            token.append(current);
            tokenStarted = true;
        }
        if (quote != 0) {
            throw new IllegalArgumentException("Command contains an unmatched quote");
        }
        if (tokenStarted) {
            result.add(token.toString());
        }
        return result;
    }

}
