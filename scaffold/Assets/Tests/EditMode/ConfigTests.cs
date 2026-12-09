using System;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using NUnit.Framework;
using UnityEditor;
using UnityEngine;
using UnityEngine.Rendering;

namespace Scaffold.Tests.EditMode
{
    /// <summary>Pinned project settings for the Linux 1920x1080 scaffold.</summary>
    public class ConfigTests
    {
        private const string MainScene = "Assets/Scenes/Main.unity";

        private static string ProjectFile(string relative)
        {
            return Path.Combine(Path.GetDirectoryName(Application.dataPath) ?? ".", relative);
        }

        private static string ReadSetting(string key)
        {
            var match = Regex.Match(File.ReadAllText(ProjectFile("ProjectSettings/ProjectSettings.asset")),
                "^\\s*" + Regex.Escape(key) + ":\\s*(\\S+)\\s*$", RegexOptions.Multiline);
            return match.Success ? match.Groups[1].Value : null;
        }

        [Test]
        public void C1_InputHandlerIsInputSystemOnly()
        {
            Assert.AreEqual("1", ReadSetting("activeInputHandler"),
                "Player input must be Input System Package (New) only.");
        }

        [Test]
        public void C2_UrpUsesThe2DRenderer()
        {
            var pipeline = QualitySettings.renderPipeline != null
                ? QualitySettings.renderPipeline
                : GraphicsSettings.currentRenderPipeline;
            Assert.IsNotNull(pipeline, "No render pipeline asset is assigned.");
            Assert.That(pipeline.GetType().Name, Does.Contain("UniversalRenderPipelineAsset"));

            var pipelinePath = AssetDatabase.GetAssetPath(pipeline);
            Assert.IsNotEmpty(pipelinePath, "The active pipeline asset has no path.");

            var renderer = AssetDatabase.LoadMainAssetAtPath("Assets/Settings/Renderer2D.asset");
            Assert.IsNotNull(renderer, "Renderer2D asset is missing.");
            Assert.That(renderer.GetType().Name, Does.Contain("Renderer2D"));

            var rendererGuid = Regex.Match(
                File.ReadAllText(ProjectFile("Assets/Settings/Renderer2D.asset.meta")),
                "guid: ([0-9a-f]{32})").Groups[1].Value;
            Assert.IsNotEmpty(rendererGuid, "Renderer2D meta has no GUID.");

            var pipelineYaml = File.ReadAllText(ProjectFile(pipelinePath));
            Assert.That(pipelineYaml, Does.Contain(rendererGuid),
                "The active URP asset does not reference the Renderer2D asset.");
        }

        [Test]
        public void C3_MainSceneIsInTheBuild()
        {
            var scenes = EditorBuildSettings.scenes;
            Assert.That(scenes.Any(scene => scene.path == MainScene && scene.enabled),
                "Assets/Scenes/Main.unity must be enabled in the build list.");
        }

        [Test]
        public void C4_ActiveTargetIsStandaloneLinux64()
        {
            Assert.AreEqual(BuildTarget.StandaloneLinux64, EditorUserBuildSettings.activeBuildTarget);
        }

        [Test]
        public void C5_NativeResolutionIs1920x1080Windowed()
        {
            Assert.AreEqual("1920", ReadSetting("defaultScreenWidth"));
            Assert.AreEqual("1080", ReadSetting("defaultScreenHeight"));
            Assert.AreEqual("3", ReadSetting("fullscreenMode"), "Expected Windowed (3) for deterministic captures.");
            Assert.IsNotEmpty(ReadSetting("productName"));
            Assert.IsNotEmpty(ReadSetting("companyName"));
        }
    }
}
