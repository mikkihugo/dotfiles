use anyhow::{Context, bail};
use rmcp::{
    ServerHandler, ServiceExt,
    model::{
        CallToolRequestParams, CallToolResponse, ErrorData, ListToolsResult,
        PaginatedRequestParams, ServerCapabilities, ServerConfig,
    },
    service::{Peer, RequestContext, RoleClient, RoleServer},
    transport::{
        StreamableHttpClientTransport, stdio,
        streamable_http_client::StreamableHttpClientTransportConfig,
    },
};
use std::path::PathBuf;
use std::time::Duration;

const BOARD_IO_TIMEOUT: Duration = Duration::from_secs(30);

#[derive(Clone)]
struct Bridge {
    peer: Peer<RoleClient>,
    thread: String,
    board: String,
}

impl ServerHandler for Bridge {
    fn get_info(&self) -> ServerConfig {
        let mut info = ServerConfig::default();
        info.capabilities = ServerCapabilities::builder().enable_tools().build();
        info
    }
    async fn list_tools(
        &self,
        params: Option<PaginatedRequestParams>,
        _: RequestContext<RoleServer>,
    ) -> Result<ListToolsResult, ErrorData> {
        self.peer
            .list_tools(params)
            .await
            .map_err(|_| ErrorData::internal_error("board tool discovery failed", None))
    }
    async fn call_tool(
        &self,
        params: CallToolRequestParams,
        _: RequestContext<RoleServer>,
    ) -> Result<CallToolResponse, ErrorData> {
        self.call_board(params).await
    }
}

impl Bridge {
    async fn call_board(
        &self,
        mut params: CallToolRequestParams,
    ) -> Result<CallToolResponse, ErrorData> {
        let meta = params.meta.get_or_insert_with(Default::default);
        meta.0
            .0
            .insert("threadId".into(), self.thread.clone().into());
        meta.0
            .0
            .insert("sessionId".into(), self.board.clone().into());
        self.peer.call_tool_once(params).await.map_err(|_| {
            ErrorData::internal_error("board tool call failed; outcome may be unknown", None)
        })
    }
}

#[tokio::main]
async fn main() {
    if run().await.is_err() {
        eprintln!("agent-board: bridge failed");
        std::process::exit(1);
    }
}

async fn run() -> anyhow::Result<()> {
    let mut args = std::env::args().skip(1);
    let mut client = None;
    let mut state_dir = None;
    let mut lifecycle = None;
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--client" if client.is_none() => client = args.next(),
            "--state-dir" if state_dir.is_none() => state_dir = args.next().map(PathBuf::from),
            "--lifecycle" if lifecycle.is_none() => {
                lifecycle = Some(args.next().context("missing lifecycle event")?);
            }
            _ => bail!("invalid arguments"),
        }
    }
    let client = client.context("missing client")?;
    if !matches!(lifecycle.as_deref(), None | Some("started" | "finished")) {
        bail!("invalid lifecycle event");
    }
    if ![
        "codex",
        "claude",
        "grok",
        "opencode",
        "factory",
        "cursor",
        "kimi",
        "muse",
        "codex_remote",
    ]
    .contains(&client.as_str())
    {
        bail!("unknown client");
    }
    let state_dir = match state_dir {
        Some(dir) => dir,
        None => default_state_dir()?,
    };
    let config: serde_json::Value =
        serde_json::from_slice(&std::fs::read(state_dir.join("participants.json"))?)?;
    let port = config["port"]
        .as_u64()
        .filter(|port| (1..=65535).contains(port))
        .context("invalid port")?;
    let thread = config["clients"][&client]
        .as_str()
        .filter(|s| !s.is_empty())
        .context("participant not enrolled")?
        .to_owned();
    let board = config["board"]
        .as_str()
        .filter(|s| !s.is_empty())
        .context("invalid board")?
        .to_owned();
    let token = std::fs::read_to_string(state_dir.join("backend-token"))?;
    if token.trim().is_empty() {
        bail!("empty credential");
    }
    let http = reqwest::Client::builder()
        .no_proxy()
        .redirect(reqwest::redirect::Policy::none())
        .connect_timeout(BOARD_IO_TIMEOUT)
        .read_timeout(BOARD_IO_TIMEOUT)
        .build()?;
    let cfg = StreamableHttpClientTransportConfig::with_uri(format!("http://127.0.0.1:{port}/mcp"))
        .auth_header(token.trim())
        .reinit_on_expired_session(true)
        .max_concurrent_requests(1);
    let upstream = ().serve(StreamableHttpClientTransport::with_client(http, cfg)).await?;
    let bridge = Bridge {
        peer: upstream.peer().clone(),
        thread,
        board,
    };
    if let Some(event) = lifecycle {
        let arguments = serde_json::json!({
            "channel_name": "agent-job-lifecycle",
            "text": format!("{client} job {event}"),
        });
        let result = bridge
            .call_board(
                CallToolRequestParams::new("post").with_arguments(
                    arguments
                        .as_object()
                        .context("missing post arguments")?
                        .clone(),
                ),
            )
            .await
            .map_err(|error| anyhow::anyhow!(error))?;
        if !matches!(result, CallToolResponse::Complete(result) if result.is_error != Some(true)) {
            bail!("board rejected lifecycle post");
        }
    } else {
        bridge.serve(stdio()).await?.waiting().await?;
    }
    upstream.cancel().await?;
    Ok(())
}

/// `$XDG_STATE_HOME/shared-agent-board`, else `$HOME/.local/state/shared-agent-board`.
/// Empty or relative values are ignored, as the XDG Base Directory spec requires.
fn default_state_dir() -> anyhow::Result<PathBuf> {
    let absolute = |name: &str| {
        std::env::var_os(name)
            .map(PathBuf::from)
            .filter(|path| path.is_absolute())
    };
    if let Some(state) = absolute("XDG_STATE_HOME") {
        return Ok(state.join("shared-agent-board"));
    }
    let home = absolute("HOME").context("HOME is not an absolute path")?;
    Ok(home.join(".local/state/shared-agent-board"))
}
