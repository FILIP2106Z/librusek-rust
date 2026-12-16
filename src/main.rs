use librusek_rust::LibrusClient;

#[tokio::main]
async fn main() {
    println!("Librusek Rust Core initialized.");
    let client = LibrusClient::new();
    println!("Client created successfully. Ready for Android JNI / CLI use.");
}
