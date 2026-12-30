## MODIFIED Requirements

### Requirement: Built-in SAM evidence

The skill SHALL include a SAM 2.1 tracking step, using model `facebook/sam2.1-hiera-large` at a pinned revision, inside a dedicated environment at `~/.codex-pro/sam-env/` that also holds the model weights; the installation SHALL download only the files the tracking loads. Before the first installation, the skill SHALL state the estimated download size and SHALL install only after the user agrees; tracking SHALL use only files already present, and tracking and the installation check SHALL load the model by the path of its pinned download in that environment, never by a name that a folder of the project can take, and whatever folder `HF_HUB_CACHE` or `HUGGINGFACE_HUB_CACHE` names. The installation SHALL take its packages and its Python from where the settings of the user say, never from where a file of the project says: `uv` SHALL be started in `/`, and a `uv` of the project that only a relative entry of `PATH` names SHALL count as missing. Tracking SHALL follow one class that has a key-point definition, take the frame order from the order the images were given, use frames where both claim sets agree as anchors with the agreed positions as prompt points, and SHALL re-anchor at every run of agreeing frames. An object SHALL count as present in a frame only when the model's object score says so. When the masks of two tracked objects in a frame have intersection-over-union greater than 0.5, that frame SHALL be marked invalid and SHALL NOT be used to settle a disagreement. SAM measures the tip of each tracked mask, the point farthest from where the object enters the view, so SAM evidence for positions and relations SHALL be used only when the vocabulary declares `track_point: tip`, saying that the tracked class's key point is that tip; without it SAM SHALL give count evidence only. SAM evidence SHALL apply only to count and position disagreements of the tracked class and to relations whose two classes are both the tracked class. The tracking output SHALL be recorded when it is written and checked before it is used. The SAM step SHALL run before the zoom round, so a failed zoom request does not discard it. When the environment is not installed or the user declines installation, the result file SHALL record `sam_status: not_installed` and the run SHALL continue without failing.

#### Scenario: Collapsed masks are not evidence

- **WHEN** two tracked objects have masks with intersection-over-union 0.7 in a disputed frame
- **THEN** that frame is marked invalid and the disagreement is not settled by SAM

#### Scenario: Declined installation degrades gracefully

- **WHEN** the user declines the SAM installation
- **THEN** the run completes, the result file records `sam_status: not_installed`, and disagreements that needed SAM are marked `unverifiable`

#### Scenario: The project names another package index

- **WHEN** the user agrees to the installation in a project whose `uv.toml` or `pyproject.toml` names another package index
- **THEN** `uv` runs in `/` for every step of the installation, and no request goes to that index, also when the project is the home directory or holds it

##### Example: a project with its own uv.toml

- **GIVEN** a project directory whose `uv.toml` sets `http://127.0.0.1:9/simple` as the default index
- **WHEN** `sam_env.sh install --yes` runs in that directory
- **THEN** `uv venv` and `uv pip install` are both started in `/`

#### Scenario: The project holds a folder with the name of the model

- **WHEN** the project holds a folder `facebook/sam2.1-hiera-large` with a model in it
- **THEN** tracking loads the pinned download from `~/.codex-pro/sam-env/`, and with no download there the SAM step reports `not_installed`

#### Scenario: Another class is not settled by SAM

- **WHEN** SAM tracked two instruments and the disagreement is a count mismatch on suture threads
- **THEN** the SAM measurement is not used for that disagreement
