-- Rex configuration. Reload with `rex config reload`.

-- MARK: Agents
-- The orchestrator's actions (cmd+shift+j next agent needing me, cmd+shift+o back to the orchestrator).
dofile(os.getenv("HOME") .. "/Developer/orchestrator/rex/agents.lua")

-- MARK: Tracks
-- cmd+shift+h floats the tracks pane, cmd+shift+k jumps to the track that needs you most.
dofile(os.getenv("HOME") .. "/Developer/prism/rex/tracks.lua")
