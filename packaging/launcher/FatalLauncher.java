import java.io.IOException;
import java.io.PrintWriter;
import java.io.StringWriter;
import java.net.URISyntaxException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

import org.jruby.embed.LocalContextScope;
import org.jruby.embed.LocalVariableBehavior;
import org.jruby.embed.PathType;
import org.jruby.embed.ScriptingContainer;

public final class FatalLauncher {
    private static final String SMOKE_FLAG = "--smoke-check";
    private static final String APP_DIR_NAME = "payload";

    private FatalLauncher() {
    }

    public static void main(String[] args) {
        try {
            Path appDir = resolveAppDir();
            Path payloadDir = Files.isDirectory(appDir.resolve(APP_DIR_NAME)) ? appDir.resolve(APP_DIR_NAME) : appDir;
            boolean smokeCheck = args.length == 1 && SMOKE_FLAG.equals(args[0]);
            runJRuby(payloadDir, args, smokeCheck);
        } catch (Throwable error) {
            reportFailure(error);
            System.exit(1);
        }
    }

    private static Path resolveAppDir() throws URISyntaxException {
        String appPath = System.getProperty("jpackage.app-path");
        if (appPath != null && !appPath.isBlank()) {
            Path launcherPath = Path.of(appPath).toAbsolutePath().normalize();
            Path parent = launcherPath.getParent();
            if (parent != null) {
                // Handle Windows (parent/app), macOS (Contents/MacOS/../app), and Linux (bin/../lib/app).
                Path[] candidates = {
                        parent.resolve("app"),
                        parent.getParent() != null ? parent.getParent().resolve("app") : null,
                        parent.getParent() != null ? parent.getParent().resolve("lib").resolve("app") : null
                };
                for (Path candidate : candidates) {
                    if (candidate != null && Files.isDirectory(candidate)) {
                        return candidate;
                    }
                }
            }
        }
        Path codeSource = Path.of(FatalLauncher.class.getProtectionDomain().getCodeSource().getLocation().toURI())
                .toAbsolutePath()
                .normalize();
        return Files.isDirectory(codeSource) ? codeSource : codeSource.getParent();
    }

    private static void runJRuby(Path payloadDir, String[] args, boolean smokeCheck) {
        Path libDir = payloadDir.resolve("lib");
        Path jrubyFxLibDir = payloadDir.resolve("gems").resolve("jrubyfx-2.0.0-java").resolve("lib");
        Path entryScript = payloadDir.resolve("bin").resolve("fatal.rb");

        if (!Files.isRegularFile(entryScript)) {
            throw new IllegalStateException("Missing entrypoint script: " + entryScript);
        }
        if (!Files.isDirectory(jrubyFxLibDir)) {
            throw new IllegalStateException("Missing bundled jrubyfx library: " + jrubyFxLibDir);
        }

        Map<String, String> env = new HashMap<>(System.getenv());
        env.put("FATAL_ENV_APPLIED", "1");
        env.remove("JAVA_HOME");
        env.remove("JRUBY_HOME");
        env.remove("JAVAFX_HOME");
        System.setProperty("fatal.app.dir", payloadDir.toString());

        ScriptingContainer container = new ScriptingContainer(LocalContextScope.SINGLETHREAD, LocalVariableBehavior.TRANSIENT);
        try {
            container.setEnvironment(env);
            container.setCurrentDirectory(payloadDir.toString());
            container.setLoadPaths(List.of(libDir.toString(), jrubyFxLibDir.toString()));
            if (smokeCheck) {
                runSmokeCheck(container, payloadDir);
                return;
            }
            container.setArgv(args);
            container.setScriptFilename(entryScript.toString());
            container.runScriptlet("$PROGRAM_NAME = '" + rubyEscape(entryScript.toString()) + "'");
            container.runScriptlet(PathType.ABSOLUTE, entryScript.toString());
        } finally {
            container.terminate();
        }
    }

    private static void runSmokeCheck(ScriptingContainer container, Path payloadDir) {
        String script = String.join("\n",
                "require 'java'",
                "require 'jrubyfx'",
                "require 'fatal/sheet'",
                "require 'fatal/export/pdf_template_overlay'",
                "require 'fatal/ui/workspace_tabs'",
                "%w[",
                "  javafx.application.Platform",
                "  javafx.fxml.FXMLLoader",
                "  javafx.scene.control.Button",
                "  org.apache.pdfbox.Loader",
                "  org.apache.pdfbox.io.RandomAccessReadBuffer",
                "  org.apache.fontbox.ttf.TTFParser",
                "  org.apache.commons.logging.LogFactory",
                "  java.awt.Color",
                "].each { |name| Java::JavaLang::Class.for_name(name) }",
                "en_title = Fatal::I18n.t('en', 'ui.title')",
                "ru_title = Fatal::I18n.t('ru', 'ui.title')",
                "raise 'Missing EN ui.title' if en_title == 'ui.title' || en_title.empty?",
                "raise 'Missing RU ui.title' if ru_title == 'ui.title' || ru_title.empty?",
                "raise 'Missing assets icon dir' unless File.directory?(Fatal::UI::BookTheme::ICON_DIR)",
                "character = Fatal::Rules::Generator.new(random: Random.new(42)).generate(name: 'Smoke', race: 'Human', gender: 'Male', age_years: 25)",
                "rendered_en = Fatal::Sheet.render(character, locale: :en)",
                "rendered_ru = Fatal::Sheet.render(character, locale: :ru)",
                "raise 'Rendered sheet too short' if rendered_en.to_s.length < 100 || rendered_ru.to_s.length < 100",
                "require 'digest'",
                "en_sheet = File.join(Java::JavaLang::System.getProperty('fatal.app.dir'), 'source', 'F.A.T.A.L. - Character Sheet.pdf')",
                "ru_sheet = File.join(Java::JavaLang::System.getProperty('fatal.app.dir'), 'source', 'F.A.T.A.L. - Character Sheet (RU).pdf')",
                "[en_sheet, ru_sheet].each do |sheet_path|",
                "  raise \"Missing bundled sheet PDF: #{sheet_path}\" unless File.file?(sheet_path)",
                "  sha = Digest::SHA256.file(sheet_path).hexdigest",
                "  raise \"Unexpected sheet PDF checksum for #{sheet_path}: #{sha}\" unless Fatal::Export::PdfTemplateOverlay::SAFE_TEMPLATE_SHA256S.include?(sha)",
                "end",
                "doc = Java::OrgApachePdfboxPdmodel::PDDocument.new",
                "doc.close",
                "app_dir = File.expand_path(Java::JavaLang::System.getProperty('fatal.app.dir'))",
                "workspace = File.expand_path(Fatal::UI::WorkspaceTabs.default_workspace_dir)",
                "raise 'Empty default workspace dir' if workspace.to_s.empty?",
                "raise \"Workspace dir must not reside inside packaged app dir: #{workspace}\" if workspace == app_dir || workspace.start_with?(app_dir + File::SEPARATOR)",
                "Java::JavafxApplication::Platform.exit",
                "puts 'FATAL_PACKAGED_SMOKE_OK'");
        container.setScriptFilename(payloadDir.resolve("smoke_check.rb").toString());
        container.runScriptlet(script);
    }

    private static String rubyEscape(String value) {
        return value.replace("\\", "\\\\").replace("'", "\\'");
    }

    private static void reportFailure(Throwable error) {
        StringWriter trace = new StringWriter();
        error.printStackTrace(new PrintWriter(trace));
        String message = trace.toString();
        System.err.println(message);

        Path logBase = resolveLogBaseDir();
        if (logBase == null) {
            return;
        }
        try {
            Files.createDirectories(logBase);
            Path logFile = logBase.resolve("launcher-error.log");
            Files.writeString(logFile, message, StandardCharsets.UTF_8);
        } catch (IOException ignored) {
            // Preserve original startup error if writing the diagnostic log fails.
        }
    }

    private static Path resolveLogBaseDir() {
        String os = System.getProperty("os.name", "").toLowerCase(Locale.ROOT);
        if (os.contains("win")) {
            String localAppData = System.getenv("LOCALAPPDATA");
            if (localAppData != null && !localAppData.isBlank()) {
                return Path.of(localAppData, "fatal-character-sheet");
            }
        } else if (os.contains("mac")) {
            String userHome = System.getProperty("user.home");
            if (userHome != null && !userHome.isBlank()) {
                return Path.of(userHome, "Library", "Application Support", "fatal-character-sheet");
            }
        } else {
            String xdgState = System.getenv("XDG_STATE_HOME");
            if (xdgState != null && !xdgState.isBlank()) {
                return Path.of(xdgState, "fatal-character-sheet");
            }
        }
        String userHome = System.getProperty("user.home");
        if (userHome != null && !userHome.isBlank()) {
            return Path.of(userHome, ".fatal-character-sheet");
        }
        return null;
    }
}
