default:
    just --list

# Build the image, start the container, and attach to a workspace's tmux session
up workspace="default":
    ./bin/saw up {{workspace}}

# Attach to an existing workspace's tmux session
attach workspace="default":
    ./bin/saw attach {{workspace}}

# Open a plain shell in a workspace
sh workspace="default":
    ./bin/saw shell {{workspace}}

# Start Claude Code in a workspace (installs it on first use)
cc workspace="default":
    ./bin/saw agent start claude {{workspace}}

# Start Codex in a workspace (installs it on first use)
cx workspace="default":
    ./bin/saw agent start codex {{workspace}}

# Start Claude Code against a GLM-compatible endpoint (needs sandbox-home/.glm.env)
ccglm workspace="default":
    ./bin/saw agent start claude-glm {{workspace}}

# Create a new workspace directory
create workspace:
    ./bin/saw create {{workspace}}

# List known workspaces
list:
    ./bin/saw list

# Show container and tmux session status
status:
    ./bin/saw status

# Stop the container
down:
    ./bin/saw down

# Stop the container and remove volumes
reset:
    ./bin/saw reset

# Check that Docker/Compose are available and set up correctly
doctor:
    ./bin/saw doctor
