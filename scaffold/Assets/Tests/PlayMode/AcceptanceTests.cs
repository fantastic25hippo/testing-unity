using System;
using System.Collections;
using NUnit.Framework;
using UnityEngine;
using UnityEngine.InputSystem;
using UnityEngine.InputSystem.Controls;
using UnityEngine.Rendering.Universal;
using UnityEngine.SceneManagement;
using UnityEngine.TestTools;
using Object = UnityEngine.Object;

namespace Scaffold.Tests.PlayMode
{
    /// <summary>
    /// AC1-AC7: the read-only acceptance contract copied into every game.
    /// The empty scaffold is expected to fail AC3-AC6; Phase 3 gameplay makes them green.
    /// </summary>
    public class AcceptanceTests : InputTestFixture
    {
        private const string MainScene = "Main";
        private static readonly Vector2[] NoPositions = Array.Empty<Vector2>();

        private GameRoot root;

        private IEnumerator LoadMain()
        {
            var operation = SceneManager.LoadSceneAsync(MainScene, LoadSceneMode.Single);
            Assert.That(operation, Is.Not.Null, "Main scene is missing from the build list.");
            while (!operation.isDone)
                yield return null;
            yield return null;

            var roots = Object.FindObjectsByType<GameRoot>(FindObjectsInactive.Exclude);
            Assert.That(roots.Length, Is.EqualTo(1), "expected exactly one GameRoot");
            root = roots[0];
        }

        private IEnumerator Frames(int count)
        {
            for (var i = 0; i < count; i++)
            {
                InputSystem.Update();
                yield return null;
            }
        }

        [UnityTest]
        public IEnumerator AC1_SceneBootContract()
        {
            yield return LoadMain();

            Assert.That(root.State, Is.EqualTo(RunState.Title));
            Assert.That(root.Hearts, Is.EqualTo(root.StartingHearts));
            Assert.That(root.RunSerial, Is.EqualTo(0));

            Assert.That(Object.FindObjectsByType<Camera>(FindObjectsInactive.Exclude).Length,
                Is.EqualTo(1), "expected exactly one camera");
            Assert.That(Object.FindObjectsByType<Light2D>(FindObjectsInactive.Exclude).Length,
                Is.EqualTo(1), "expected exactly one 2D light");
            Assert.That(Object.FindObjectsByType<RunProbe>(FindObjectsInactive.Exclude).Length,
                Is.EqualTo(1), "expected exactly one RunProbe");
        }

        [UnityTest]
        public IEnumerator AC2_StartEntersPlayingOnce()
        {
            yield return LoadMain();

            root.StartRun();
            Assert.That(root.State, Is.EqualTo(RunState.Playing));
            Assert.That(root.RunSerial, Is.EqualTo(1));
            Assert.That(root.PlayEntryCount, Is.EqualTo(1));

            root.StartRun();
            Assert.That(root.State, Is.EqualTo(RunState.Playing));
            Assert.That(root.RunSerial, Is.EqualTo(1), "StartRun must not start a second run");
            Assert.That(root.PlayEntryCount, Is.EqualTo(1));

            yield return Frames(3);
            Assert.That(root.State, Is.EqualTo(RunState.Playing));
        }

        [UnityTest]
        public IEnumerator AC3_MoveInputChangesPlayerPosition()
        {
            yield return LoadMain();
            var keyboard = InputSystem.AddDevice<Keyboard>();

            root.TestConfigureRun(3, Vector2.zero, new[] { new Vector2(99f, 99f) }, NoPositions);
            root.StartRun();

            yield return Move(keyboard.rightArrowKey, Vector2.right);
            root.RestartRun();
            yield return Move(keyboard.leftArrowKey, Vector2.left);
            root.RestartRun();
            yield return Move(keyboard.upArrowKey, Vector2.up);
            root.RestartRun();
            yield return Move(keyboard.downArrowKey, Vector2.down);
        }

        private IEnumerator Move(KeyControl key, Vector2 direction)
        {
            var start = root.PlayerPosition;
            Press(key);
            yield return Frames(20);
            Release(key);
            yield return Frames(2);

            var delta = root.PlayerPosition - start;
            Assert.That(Vector2.Dot(delta, direction), Is.GreaterThan(0.05f),
                "pressing " + key.name + " did not move the player toward " + direction);
        }

        [UnityTest]
        public IEnumerator AC4_HazardContactCostsHearts()
        {
            yield return LoadMain();

            root.TestConfigureRun(3, Vector2.zero, new[] { new Vector2(99f, 99f) },
                new[] { new Vector2(0.5f, 0f) });
            root.StartRun();
            yield return Frames(2);

            root.TestSetPlayerPosition(new Vector2(0.5f, 0f));
            yield return Frames(90);
            root.TestSetPlayerPosition(new Vector2(-3f, 0f));
            yield return Frames(2);

            Assert.That(root.Hearts, Is.LessThan(3), "hazard contact must cost at least one heart");
        }

        [UnityTest]
        public IEnumerator AC5_ZeroHeartsLoses()
        {
            yield return LoadMain();

            root.TestConfigureRun(1, Vector2.zero, new[] { new Vector2(99f, 99f) }, new[] { Vector2.zero });
            root.StartRun();
            yield return Frames(90);

            Assert.That(root.Hearts, Is.EqualTo(0));
            Assert.That(root.State, Is.EqualTo(RunState.Lost));
        }

        [UnityTest]
        public IEnumerator AC6_AllCellsWin()
        {
            yield return LoadMain();

            root.TestConfigureRun(3, Vector2.zero, new[] { Vector2.zero }, NoPositions);
            root.StartRun();
            yield return Frames(5);

            Assert.That(root.CellsRemaining, Is.EqualTo(0));
            Assert.That(root.State, Is.EqualTo(RunState.Won));
        }

        [UnityTest]
        public IEnumerator AC7_RestartResetsTheRun()
        {
            yield return LoadMain();

            root.TestConfigureRun(3, Vector2.zero, new[] { new Vector2(1f, 0f) }, NoPositions);
            root.StartRun();
            root.TestSetPlayerPosition(new Vector2(1f, 0f));
            yield return Frames(3);

            root.RestartRun();
            Assert.That(root.State, Is.EqualTo(RunState.Playing));
            Assert.That(root.Hearts, Is.EqualTo(3));
            Assert.That(root.CellsRemaining, Is.EqualTo(1), "restart must restore uncollected cells");
            Assert.That(root.RunSerial, Is.EqualTo(2));
            Assert.That(root.PlayEntryCount, Is.EqualTo(2));
        }
    }
}
