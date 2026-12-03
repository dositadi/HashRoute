use envconfig::Envconfig;

#[derive(Clone, Debug, Envconfig)]
pub struct DatabaseCfg {
    #[envconfig(from = "PG_CONN_STRING")]
    pub db_conn_string: String,
    #[envconfig(from = "PG_MAX_CONN", default = "10")]
    pub max_conn: u16,
    #[envconfig(from = "PG_ACQUIRE_TIMEOUT", default = "3")]
    pub acquire_timeout: u64,
    #[envconfig(from = "PG_IDLE_TIMEOUT", default = "4")]
    pub idle_timeout: u64,
}

impl DatabaseCfg {
    pub fn init() -> Self {
        DatabaseCfg::init_from_env().expect("Failed to load database data from environment.")
    }

    pub fn to_dsn(&self) -> String {
        self.db_conn_string.clone()
    }
}
