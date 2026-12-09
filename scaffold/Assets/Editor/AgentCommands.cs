using System;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using Unity.Pipeline.Commands;
using UnityEditor;
using UnityEditor.PackageManager;
using UnityEngine;
using UnityEngine.InputSystem;
using UnityEngine.Rendering.Universal;
using UnityEngine.SceneManagement;
using Object = UnityEngine.Object;

namespace Scaffold.Editor
{
    /// <summary>Read-only agent surface for the scaffold smoke checks.</summary>
    internal static class AgentCommands
    {
        private const string Group = "agent";
        private const string MainScene = "Assets/Scenes/Main.unity";
        private const string ExpectedUnity = "6000.6.12f1";
        private const string ExpectedInput = "1.20.1";
        private const string ExpectedUrp = "17.6.0";
        private const string ExpectedTest = "1.8.0";
        private const string ExpectedPipeline = "1.0.1";

        [CliCommand(Group, "selfcheck",
            "Report project, scene, input and build state as JSON; exits non-zero when the scaffold is not intact.",
            Effect = CommandEffect.ReadOnly)]
        internal static ExitCode Selfcheck(CommandContext cmd)
        {
            var projectRoot = Path.GetDirectoryName(Application.dataPath);
            var sceneAsset = AssetDatabase.LoadAssetAtPath<SceneAsset>(MainScene);
            var activeScene = SceneManager.GetActiveScene();
            var gameRoots = Object.FindObjectsByType<GameRoot>(FindObjectsInactive.Exclude);
            var probes = Object.FindObjectsByType<RunProbe>(FindObjectsInactive.Exclude);
            var cameras = Object.FindObjectsByType<Camera>(FindObjectsInactive.Exclude);
            var lights = Object.FindObjectsByType<Light2D>(FindObjectsInactive.Exclude);
            var inputHandler = ReadProjectSetting("activeInputHandler");
            var inputVersion = PackageVersion("com.unity.inputsystem");
            var urpVersion = PackageVersion("com.unity.render-pipelines.universal");
            var testVersion = PackageVersion("com.unity.test-framework");
            var pipelineVersion = PackageVersion("com.unity.pipeline");
            var buildScenes = EditorBuildSettings.scenes;
            var mainEnabled = buildScenes.Any(scene => scene.path == MainScene && scene.enabled);
            var unityMatch = Application.unityVersion == ExpectedUnity;
            var sceneLoaded = activeScene.path == MainScene;
            var sceneOk = sceneAsset != null && sceneLoaded && gameRoots.Length == 1 && probes.Length == 1 &&
                          cameras.Length == 1 && lights.Length == 1;
            var inputOk = inputHandler == "1" && inputVersion == ExpectedInput;
            var packagesOk = urpVersion == ExpectedUrp && testVersion == ExpectedTest &&
                             pipelineVersion == ExpectedPipeline;
            var buildOk = EditorUserBuildSettings.activeBuildTarget == BuildTarget.StandaloneLinux64 &&
                          mainEnabled && buildScenes.Length > 0;
            var ok = unityMatch && sceneOk && inputOk && buildOk && packagesOk;
            var state = gameRoots.Length == 1 && gameRoots[0] != null ? gameRoots[0].State.ToString() : "Unknown";

            cmd.Result.Write(new
            {
                ok,
                project = new
                {
                    path = projectRoot,
                    product = Application.productName,
                    company = Application.companyName,
                    unity_version = Application.unityVersion,
                    expected_unity = ExpectedUnity,
                    unity_match = unityMatch,
                    batch_mode = Application.isBatchMode,
                    editor = Application.isEditor
                },
                scene = new
                {
                    path = MainScene,
                    active = activeScene.path,
                    loaded = sceneLoaded,
                    asset_exists = sceneAsset != null,
                    game_roots = gameRoots.Length,
                    run_probes = probes.Length,
                    cameras = cameras.Length,
                    lights_2d = lights.Length,
                    run_state = state,
                    ok = sceneOk
                },
                input = new
                {
                    handler = inputHandler,
                    expected_handler = "1",
                    package = inputVersion,
                    devices = InputSystem.devices.Select(device => device.layout).ToArray(),
                    keyboard_present = Keyboard.current != null,
                    ok = inputOk
                },
                build = new
                {
                    target = "StandaloneLinux64",
                    active_target = EditorUserBuildSettings.activeBuildTarget.ToString(),
                    main_scene_enabled = mainEnabled,
                    scenes = buildScenes.Select(scene => new { path = scene.path, enabled = scene.enabled }).ToArray(),
                    ok = buildOk
                },
                packages = new
                {
                    inputsystem = inputVersion,
                    urp = urpVersion,
                    test_framework = testVersion,
                    pipeline = pipelineVersion
                }
            });

            if (ok)
                return ExitCode.Success;

            var failures = "";
            if (!unityMatch) failures += " unity-version";
            if (!sceneOk) failures += " scene";
            if (!inputOk) failures += " input";
            if (!packagesOk) failures += " packages";
            if (!buildOk) failures += " build";
            cmd.Log.Error("scaffold selfcheck failed:" + failures);
            return ExitCode.Failed;
        }

        private static string PackageVersion(string package)
        {
            try
            {
                return UnityEditor.PackageManager.PackageInfo.FindForAssetPath("Packages/" + package)?.version;
            }
            catch (Exception)
            {
                return null;
            }
        }

        private static string ReadProjectSetting(string key)
        {
            var path = Path.Combine(Path.GetDirectoryName(Application.dataPath) ?? ".",
                "ProjectSettings", "ProjectSettings.asset");
            try
            {
                var match = Regex.Match(File.ReadAllText(path), "^\\s*" + Regex.Escape(key) + ":\\s*(\\S+)\\s*$",
                    RegexOptions.Multiline);
                return match.Success ? match.Groups[1].Value : null;
            }
            catch (IOException)
            {
                return null;
            }
        }
    }
}
