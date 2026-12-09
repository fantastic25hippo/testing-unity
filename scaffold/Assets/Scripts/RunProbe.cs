using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using UnityEngine;
using UnityEngine.SceneManagement;

namespace Scaffold
{
    /// <summary>
    /// Writes one JSON document per run: frame counts, play frames/seconds, p95 frame time,
    /// state transitions, Play entries and the swapped resolution.
    ///
    /// Command line:
    ///   -probe-out &lt;path&gt;      output file (default: persistentDataPath/runprobe/&lt;run-id&gt;.json)
    ///   -probe-run-id &lt;id&gt;    run identifier
    ///   -probe-nonce &lt;nonce&gt;    evidence nonce
    ///   -probe-autostart        call GameRoot.StartRun() once the scene is live
    /// Environment fallbacks: RUN_PROBE_OUT, RUN_PROBE_RUN_ID, RUN_PROBE_NONCE,
    /// RUN_PROBE_AUTOSTART=1.
    /// </summary>
    [DisallowMultipleComponent]
    public class RunProbe : MonoBehaviour
    {
        public const int SchemaVersion = 1;
        private const int MaxSamples = 60000;

        [Serializable]
        private class Resolution
        {
            public int width;
            public int height;
            public string mode;
        }

        [Serializable]
        private class Stats
        {
            public long frames;
            public long play_frames;
            public float play_seconds;
            public float fps;
            public float p50_ms;
            public float p95_ms;
            public float p99_ms;
            public float mean_ms;
            public float max_ms;
            public int samples;
            public int samples_dropped;
        }

        [Serializable]
        private class Transition
        {
            public string from;
            public string to;
            public long frame;
            public float seconds;
            public int run_serial;
        }

        [Serializable]
        private class Document
        {
            public int schema;
            public string run_id;
            public string nonce;
            public bool nonce_present;
            public string started_at_utc;
            public string written_at_utc;
            public bool final;
            public bool editor;
            public bool batch_mode;
            public string product;
            public string unity_version;
            public string scene;
            public int build_index;
            public string output_path;
            public Resolution resolution;
            public Stats stats;
            public string state;
            public int play_entries;
            public int run_serial;
            public Transition[] state_transitions;
        }

        private readonly List<float> playFrameTimes = new List<float>(8192);
        private readonly List<Transition> transitions = new List<Transition>();
        private GameRoot root;
        private string runId;
        private string nonce;
        private string outputPath;
        private bool autoStart;
        private bool autoStarted;
        private string startedUtc;
        private int startFrame;
        private float startTime;
        private long playFrames;
        private float playStartTime;
        private int playEntries;
        private bool finalWritten;
        private float nextWriteTime;
        private int samplesDropped;

        private void Awake()
        {
            runId = ReadSetting("-probe-run-id", "RUN_PROBE_RUN_ID");
            if (string.IsNullOrEmpty(runId))
                runId = "run-" + DateTime.UtcNow.ToString("yyyyMMddTHHmmssZ", CultureInfo.InvariantCulture);
            nonce = ReadSetting("-probe-nonce", "RUN_PROBE_NONCE") ?? string.Empty;
            outputPath = ReadSetting("-probe-out", "RUN_PROBE_OUT");
            if (string.IsNullOrEmpty(outputPath))
                outputPath = Path.Combine(Application.persistentDataPath, "runprobe", runId + ".json");
            autoStart = HasFlag("-probe-autostart", "RUN_PROBE_AUTOSTART");

            startedUtc = DateTime.UtcNow.ToString("o", CultureInfo.InvariantCulture);
            startFrame = Time.frameCount;
            startTime = Time.unscaledTime;
            nextWriteTime = startTime + (Application.isEditor ? 5f : 1f);
        }

        private void Start()
        {
            BindRoot();
        }

        private void Update()
        {
            if (root == null)
                BindRoot();

            if (autoStart && !autoStarted && root != null)
            {
                autoStarted = true;
                root.StartRun();
            }

            var playing = root != null && root.State == RunState.Playing;
            if (playing)
            {
                if (playFrames == 0)
                    playStartTime = Time.unscaledTime;
                // Skip the first rendered play frame: it carries scene-load cost.
                if (playFrames > 0)
                {
                    if (playFrameTimes.Count < MaxSamples)
                        playFrameTimes.Add(Time.unscaledDeltaTime * 1000f);
                    else
                        samplesDropped++;
                }
                playFrames++;
            }

            if (Time.unscaledTime >= nextWriteTime)
            {
                nextWriteTime = Time.unscaledTime + (Application.isEditor ? 5f : 1f);
                Write(false);
            }
        }

        private void BindRoot()
        {
            if (root != null)
                return;
            root = GameRoot.Instance;
            if (root == null)
                root = FindAnyObjectByType<GameRoot>();
            if (root != null)
                root.StateChanged += OnStateChanged;
        }

        private void OnDestroy()
        {
            if (root != null)
                root.StateChanged -= OnStateChanged;
        }

        private void OnDisable()
        {
            Write(true);
        }

        private void OnApplicationQuit()
        {
            Write(true);
        }

        private void OnStateChanged(RunState from, RunState to)
        {
            if (to == RunState.Playing)
            {
                playEntries++;
                playFrames = 0;
                playStartTime = Time.unscaledTime;
                playFrameTimes.Clear();
                samplesDropped = 0;
            }

            transitions.Add(new Transition
            {
                from = from.ToString(),
                to = to.ToString(),
                frame = Time.frameCount,
                seconds = Time.unscaledTime - startTime,
                run_serial = root != null ? root.RunSerial : 0
            });
        }

        private void Write(bool final)
        {
            if (final && finalWritten)
                return;
            if (final)
                finalWritten = true;

            var stats = BuildStats();
            var doc = new Document
            {
                schema = SchemaVersion,
                run_id = runId,
                nonce = nonce,
                nonce_present = !string.IsNullOrEmpty(nonce),
                started_at_utc = startedUtc,
                written_at_utc = DateTime.UtcNow.ToString("o", CultureInfo.InvariantCulture),
                final = final,
                editor = Application.isEditor,
                batch_mode = Application.isBatchMode,
                product = Application.productName,
                unity_version = Application.unityVersion,
                scene = SceneManager.GetActiveScene().name,
                build_index = SceneManager.GetActiveScene().buildIndex,
                output_path = outputPath,
                resolution = new Resolution
                {
                    width = Screen.width,
                    height = Screen.height,
                    mode = Screen.fullScreenMode.ToString()
                },
                stats = stats,
                state = root != null ? root.State.ToString() : "Unknown",
                play_entries = playEntries,
                run_serial = root != null ? root.RunSerial : 0,
                state_transitions = transitions.ToArray()
            };

            try
            {
                var directory = Path.GetDirectoryName(outputPath);
                if (!string.IsNullOrEmpty(directory))
                    Directory.CreateDirectory(directory);
                var temporary = outputPath + ".tmp";
                File.WriteAllText(temporary, JsonUtility.ToJson(doc, true));
                if (File.Exists(outputPath))
                    File.Replace(temporary, outputPath, null);
                else
                    File.Move(temporary, outputPath);
            }
            catch (Exception exception)
            {
                Debug.LogError("RunProbe: could not write '" + outputPath + "': " + exception.Message, this);
            }
        }

        private Stats BuildStats()
        {
            var values = playFrameTimes.ToArray();
            Array.Sort(values);
            var count = values.Length;
            var sum = 0f;
            for (var i = 0; i < count; i++)
                sum += values[i];

            var stats = new Stats
            {
                frames = Time.frameCount - startFrame,
                play_frames = playFrames,
                play_seconds = playFrames > 0 ? Time.unscaledTime - playStartTime : 0f,
                samples = count,
                samples_dropped = samplesDropped
            };
            if (count > 0)
            {
                stats.p50_ms = values[Mathf.Clamp((int)(0.50f * (count - 1)), 0, count - 1)];
                stats.p95_ms = values[Mathf.Clamp(Mathf.CeilToInt(0.95f * (count - 1)), 0, count - 1)];
                stats.p99_ms = values[Mathf.Clamp(Mathf.CeilToInt(0.99f * (count - 1)), 0, count - 1)];
                stats.mean_ms = sum / count;
                stats.max_ms = values[count - 1];
            }
            if (stats.play_seconds > 0f)
                stats.fps = stats.play_frames / stats.play_seconds;
            return stats;
        }

        private static bool HasFlag(string argument, string environment)
        {
            var args = Environment.GetCommandLineArgs();
            for (var i = 0; i < args.Length; i++)
                if (args[i] == argument)
                    return true;
            return Environment.GetEnvironmentVariable(environment) == "1";
        }

        private static string ReadSetting(string argument, string environment)
        {
            var args = Environment.GetCommandLineArgs();
            for (var i = 0; i < args.Length; i++)
            {
                if (args[i] == argument && i + 1 < args.Length)
                    return args[i + 1];
                var prefix = argument + "=";
                if (args[i].StartsWith(prefix, StringComparison.Ordinal))
                    return args[i].Substring(prefix.Length);
            }
            return Environment.GetEnvironmentVariable(environment);
        }
    }
}
