use anyhow::Result;
use hashroute::internal::platform::app::application::Application;

#[tokio::main]
async fn main() -> Result<()> {
    // Load `.env` if there is one (local dev). On a host the variables come
    // from the environment and there is no file, which is fine.
    dotenvy::dotenv().ok();

    let app = Application::default();

    app.start_server().await?;

    Ok(())
}
