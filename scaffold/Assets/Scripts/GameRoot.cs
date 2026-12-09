using System;
using System.Collections.Generic;
using UnityEngine;
using UnityEngine.InputSystem;

namespace Scaffold
{
    /// <summary>Run lifecycle shared by the game, the probe and the acceptance tests.</summary>
    public enum RunState
    {
        Title,
        Playing,
        Won,
        Lost
    }

    /// <summary>
    /// Sole gameplay seam. The game adds movement, cells, hazards and win/lose logic here;
    /// the probe and the acceptance tests observe only this surface.
    ///
    /// Control contract (enforced by AcceptanceTests AC2, AC3 and AC7):
    ///   move  - WASD or arrow keys
    ///   start - Space or Enter
    ///   restart - R
    /// </summary>
    [DisallowMultipleComponent]
    public class GameRoot : MonoBehaviour
    {
        public static GameRoot Instance { get; private set; }

        [SerializeField] private int startingHearts = 3;

        private readonly List<Vector2> cells = new List<Vector2>();
        private readonly List<Vector2> hazards = new List<Vector2>();
        private readonly List<bool> collected = new List<bool>();
        private Vector2 playerStart;
        private int heartsOnStart = 3;

        public RunState State { get; private set; } = RunState.Title;
        public int Hearts { get; private set; }
        public int StartingHearts => heartsOnStart;
        public int RunSerial { get; private set; }
        public int PlayEntryCount { get; private set; }
        public Vector2 PlayerPosition { get; private set; }
        public IReadOnlyList<Vector2> CellPositions => cells;
        public IReadOnlyList<Vector2> HazardPositions => hazards;
        public int CellsRemaining
        {
            get
            {
                var remaining = 0;
                for (var i = 0; i < collected.Count; i++)
                    if (!collected[i])
                        remaining++;
                return remaining;
            }
        }

        /// <summary>(previous, next) on every state change, including start and restart.</summary>
        public event Action<RunState, RunState> StateChanged;

        private void Awake()
        {
            if (Instance != null && Instance != this)
            {
                Debug.LogError("GameRoot: more than one instance in the scene.", this);
                enabled = false;
                return;
            }

            Instance = this;
            heartsOnStart = Mathf.Max(1, startingHearts);
            Hearts = heartsOnStart;
            PlayerPosition = playerStart;
        }

        private void OnDestroy()
        {
            if (Instance == this)
                Instance = null;
        }

        /// <summary>Title -> Playing. No-op in any other state.</summary>
        public void StartRun()
        {
            if (State != RunState.Title)
                return;
            EnterPlaying();
        }

        /// <summary>Restart from any state. Resets hearts, position and collected cells.</summary>
        public void RestartRun()
        {
            EnterPlaying();
        }

        // Scaffold: add gameplay here (movement, cell/hazard overlap, win/lose).
        // The empty scaffold deliberately leaves this body empty; see AC3-AC6.
        private void Update()
        {
            if (State != RunState.Playing)
                return;
        }

        /// <summary>Reads the control contract's movement axes (WASD or arrows).</summary>
        protected Vector2 ReadMoveInput()
        {
            var keyboard = Keyboard.current;
            if (keyboard == null)
                return Vector2.zero;

            var x = 0f;
            var y = 0f;
            if (keyboard.aKey.isPressed || keyboard.leftArrowKey.isPressed) x -= 1f;
            if (keyboard.dKey.isPressed || keyboard.rightArrowKey.isPressed) x += 1f;
            if (keyboard.sKey.isPressed || keyboard.downArrowKey.isPressed) y -= 1f;
            if (keyboard.wKey.isPressed || keyboard.upArrowKey.isPressed) y += 1f;
            return new Vector2(x, y);
        }

        private void EnterPlaying()
        {
            var previous = State;
            Hearts = heartsOnStart;
            PlayerPosition = playerStart;
            for (var i = 0; i < collected.Count; i++)
                collected[i] = false;
            RunSerial++;
            PlayEntryCount++;
            State = RunState.Playing;
            StateChanged?.Invoke(previous, State);
        }

        /// <summary>Transitions to a terminal state. Used by the game's own logic.</summary>
        protected void SetState(RunState next)
        {
            if (State == next)
                return;
            var previous = State;
            State = next;
            StateChanged?.Invoke(previous, next);
        }

#if UNITY_EDITOR
        // Editor-compiled, batch/test-only arrangement hooks. Excluded from player builds.
        // A non-batch Editor session throws: run these through `unity test` (-batchmode -runTests).

        private static void RequireBatchTestContext()
        {
            if (!Application.isBatchMode)
                throw new InvalidOperationException(
                    "GameRoot test hooks are batch/test-only; run Unity with -batchmode -runTests (unity test).");
        }

        public void TestConfigureRun(
            int hearts,
            Vector2 start,
            IReadOnlyList<Vector2> cellPositions,
            IReadOnlyList<Vector2> hazardPositions)
        {
            RequireBatchTestContext();
            SetState(RunState.Title);
            RunSerial = 0;
            PlayEntryCount = 0;
            heartsOnStart = Mathf.Max(1, hearts);
            Hearts = heartsOnStart;
            playerStart = start;
            PlayerPosition = start;
            cells.Clear();
            hazards.Clear();
            collected.Clear();
            for (var i = 0; i < cellPositions.Count; i++)
            {
                cells.Add(cellPositions[i]);
                collected.Add(false);
            }
            for (var i = 0; i < hazardPositions.Count; i++)
                hazards.Add(hazardPositions[i]);
        }

        public void TestSetPlayerPosition(Vector2 position)
        {
            RequireBatchTestContext();
            PlayerPosition = position;
        }
#endif
    }
}
