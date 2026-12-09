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
    /// The empty scaffold is expected to fail AC2-AC7; Phase 3 gameplay makes them green.
    /// Arrangement uses editor-only, batch/test-only hooks; every run starts and restarts
    /// through the declared control contract.
    /// </summary>
    public class AcceptanceTests : InputTestFixture
    {
        private const string MainScene = "Main";
        private const float Far = 99f;
        private static readonly Vector2[] NoPositions = Array.Empty<Vector2>();
        private static readonly Vector2[] FarCell = { new Vector2(Far, Far) };

        private GameRoot root;
        private Keyboard keyboard;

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

        private void AddKeyboard()
        {
            keyboard = InputSystem.AddDevice<Keyboard>();
        }

        private IEnumerator Frames(int count)
        {
            for (var i = 0; i < count; i++)
            {
                InputSystem.Update();
                yield return null;
            }
        }

        private IEnumerator Tap(KeyControl key)
        {
            Press(key);
            yield return Frames(2);
            Release(key);
            yield return Frames(1);
        }

        private IEnumerator StartBySpace()
        {
            yield return Tap(keyboard.spaceKey);
            Assert.That(root.State, Is.EqualTo(RunState.Playing), "Space must start the run");
        }

        private IEnumerator RunAndMove(KeyControl key, Vector2 direction, Vector2 start)
        {
            root.TestConfigureRun(3, start, FarCell, NoPositions);
            yield return StartBySpace();

            var before = root.PlayerPosition;
            Press(key);
            yield return Frames(20);
            Release(key);
            yield return Frames(2);

            var delta = root.PlayerPosition - before;
            Assert.That(Vector2.Dot(delta, direction), Is.GreaterThan(0.05f),
                "pressing " + key.name + " did not move the player toward " + direction);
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
            AddKeyboard();

            yield return StartBySpace();
            Assert.That(root.RunSerial, Is.EqualTo(1));
            Assert.That(root.PlayEntryCount, Is.EqualTo(1));

            root.TestConfigureRun(3, new Vector2(2f, 3f), FarCell, NoPositions);
            Assert.That(root.State, Is.EqualTo(RunState.Title));

            yield return Tap(keyboard.enterKey);
            Assert.That(root.State, Is.EqualTo(RunState.Playing), "Enter must start the run");
            Assert.That(root.RunSerial, Is.EqualTo(1));
            Assert.That(root.PlayEntryCount, Is.EqualTo(1));
        }

        [UnityTest]
        public IEnumerator AC3_MoveInputChangesPlayerPosition()
        {
            yield return LoadMain();
            AddKeyboard();

            var start = new Vector2(2f, 3f);
            yield return RunAndMove(keyboard.rightArrowKey, Vector2.right, start);
            yield return RunAndMove(keyboard.dKey, Vector2.right, start);
            yield return RunAndMove(keyboard.leftArrowKey, Vector2.left, start);
            yield return RunAndMove(keyboard.aKey, Vector2.left, start);
            yield return RunAndMove(keyboard.upArrowKey, Vector2.up, start);
            yield return RunAndMove(keyboard.wKey, Vector2.up, start);
            yield return RunAndMove(keyboard.downArrowKey, Vector2.down, start);
            yield return RunAndMove(keyboard.sKey, Vector2.down, start);
        }

        [UnityTest]
        public IEnumerator AC4_HazardContactCostsHearts()
        {
            yield return LoadMain();
            AddKeyboard();

            root.TestConfigureRun(3, Vector2.zero, FarCell, new[] { new Vector2(0.5f, 0f) });
            yield return StartBySpace();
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
            AddKeyboard();

            root.TestConfigureRun(1, Vector2.zero, FarCell, new[] { Vector2.zero });
            yield return StartBySpace();
            yield return Frames(90);

            Assert.That(root.Hearts, Is.EqualTo(0));
            Assert.That(root.State, Is.EqualTo(RunState.Lost));
        }

        [UnityTest]
        public IEnumerator AC6_AllCellsWin()
        {
            yield return LoadMain();
            AddKeyboard();

            root.TestConfigureRun(3, Vector2.zero, new[] { Vector2.zero }, NoPositions);
            yield return StartBySpace();
            yield return Frames(5);

            Assert.That(root.CellsRemaining, Is.EqualTo(0));
            Assert.That(root.State, Is.EqualTo(RunState.Won));
        }

        [UnityTest]
        public IEnumerator AC7_RestartResetsTheRun()
        {
            yield return LoadMain();
            AddKeyboard();

            var start = new Vector2(2f, 3f);
            root.TestConfigureRun(3, start, new[] { new Vector2(1f, 0f) }, NoPositions);
            yield return StartBySpace();
            root.TestSetPlayerPosition(new Vector2(1f, 0f));
            yield return Frames(3);

            yield return Tap(keyboard.rKey);
            Assert.That(root.State, Is.EqualTo(RunState.Playing));
            Assert.That(root.Hearts, Is.EqualTo(3));
            Assert.That(root.CellsRemaining, Is.EqualTo(1), "restart must restore uncollected cells");
            Assert.That(root.RunSerial, Is.EqualTo(2));
            Assert.That(root.PlayEntryCount, Is.EqualTo(2));
            Assert.That(root.PlayerPosition, Is.EqualTo(start), "restart must reset the player position");
        }
    }
}
