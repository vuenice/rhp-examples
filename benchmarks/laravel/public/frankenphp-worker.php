<?php

// Preload FileSessionHandler before Laravel registers HandleExceptions to avoid
// PHP 8.6's SessionHandlerInterface::create_sid() warning being promoted to FatalError.
require_once __DIR__.'/../vendor/autoload.php';
set_error_handler(static fn () => true, E_WARNING | E_DEPRECATED);
class_exists(\Illuminate\Session\FileSessionHandler::class);
restore_error_handler();

// Set a default for the application base path and public path if they are missing...
$_SERVER['APP_BASE_PATH'] = $_ENV['APP_BASE_PATH'] ?? $_SERVER['APP_BASE_PATH'] ?? __DIR__.'/..';
$_SERVER['APP_PUBLIC_PATH'] = $_ENV['APP_PUBLIC_PATH'] ?? $_SERVER['APP_PUBLIC_PATH'] ?? __DIR__;

require __DIR__.'/../vendor/laravel/octane/bin/frankenphp-worker.php';
