-- MySQL Workbench Forward Engineering

SET @OLD_UNIQUE_CHECKS=@@UNIQUE_CHECKS, UNIQUE_CHECKS=0;
SET @OLD_FOREIGN_KEY_CHECKS=@@FOREIGN_KEY_CHECKS, FOREIGN_KEY_CHECKS=0;
SET @OLD_SQL_MODE=@@SQL_MODE, SQL_MODE='ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION';

-- -----------------------------------------------------
-- Schema UFC
-- -----------------------------------------------------
DROP SCHEMA IF EXISTS `UFC` ;

-- -----------------------------------------------------
-- Schema UFC
-- -----------------------------------------------------
CREATE SCHEMA IF NOT EXISTS `UFC` DEFAULT CHARACTER SET utf8mb4 ;
USE `UFC` ;

-- -----------------------------------------------------
-- Table `UFC`.`event`
-- One row per event (event-details page).
-- ufc_id is the 16-character ID at the end of the site's URL,
-- e.g. .../event-details/b71667c778b6d9e5 -> 'b71667c778b6d9e5'.
-- The full URL is built in Python when needed, so a site URL change
-- never touches the data.
-- -----------------------------------------------------
DROP TABLE IF EXISTS `UFC`.`event` ;

CREATE TABLE IF NOT EXISTS `UFC`.`event` (
  `event_id` INT NOT NULL AUTO_INCREMENT,
  `ufc_id` CHAR(16) NOT NULL,
  `name` VARCHAR(150) NOT NULL,
  `event_date` DATE NOT NULL,
  `location` VARCHAR(150) NULL,
  PRIMARY KEY (`event_id`),
  UNIQUE INDEX `ufc_id_UNIQUE` (`ufc_id` ASC) VISIBLE)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `UFC`.`fight`
-- One row per fight. Holds facts about the fight as a whole.
-- Per-fighter stats live in fight_has_fighter.
-- -----------------------------------------------------
DROP TABLE IF EXISTS `UFC`.`fight` ;

CREATE TABLE IF NOT EXISTS `UFC`.`fight` (
  `fight_id` INT NOT NULL AUTO_INCREMENT,
  `ufc_id` CHAR(16) NOT NULL,                   -- ID from .../fight-details/<id>
  `event_id` INT NOT NULL,
  `weight_class` VARCHAR(50) NULL,              -- e.g. "Lightweight", "Women's Strawweight"
  `title_fight` TINYINT(1) NOT NULL DEFAULT 0,  -- 1 if it was for a title
  `method` VARCHAR(50) NULL,                    -- e.g. "KO/TKO", "Submission", "Decision - Unanimous"
  `method_detail` VARCHAR(150) NULL,            -- e.g. "Punches", "Rear Naked Choke", judges' scores
  `end_round` TINYINT UNSIGNED NULL,            -- round the fight ended in
  `end_time_seconds` SMALLINT UNSIGNED NULL,    -- time into that round, "4:59" -> 299
  `time_format` VARCHAR(50) NULL,               -- e.g. "3 Rnd (5-5-5)"
  `referee` VARCHAR(100) NULL,
  PRIMARY KEY (`fight_id`),
  INDEX `fk_fight_event_idx` (`event_id` ASC) VISIBLE,
  UNIQUE INDEX `ufc_id_UNIQUE` (`ufc_id` ASC) VISIBLE,
  CONSTRAINT `fk_fight_event`
    FOREIGN KEY (`event_id`)
    REFERENCES `UFC`.`event` (`event_id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `UFC`.`fighter`
-- One row per fighter. Only details that don't change fight to fight.
-- Career averages from the fighter page are left out on purpose:
-- they include future fights and would leak into ML training.
-- -----------------------------------------------------
DROP TABLE IF EXISTS `UFC`.`fighter` ;

CREATE TABLE IF NOT EXISTS `UFC`.`fighter` (
  `fighter_id` INT NOT NULL AUTO_INCREMENT,
  `ufc_id` CHAR(16) NOT NULL,                   -- ID from .../fighter-details/<id>
  `name` VARCHAR(100) NOT NULL,
  `nickname` VARCHAR(100) NULL,
  `height_inches` TINYINT UNSIGNED NULL,        -- 5' 11" -> 71
  `weight_lbs` SMALLINT UNSIGNED NULL,          -- listed weight
  `reach_inches` TINYINT UNSIGNED NULL,         -- 72" -> 72
  `stance` VARCHAR(20) NULL,                    -- Orthodox, Southpaw, Switch, ...
  `date_of_birth` DATE NULL,
  PRIMARY KEY (`fighter_id`),
  UNIQUE INDEX `ufc_id_UNIQUE` (`ufc_id` ASC) VISIBLE)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `UFC`.`fight_has_fighter`
-- One row per fighter per fight (fight totals).
-- Stats are NULL when the site doesn't have them (common for older fights).
-- "X of Y" on the site is stored as two columns: _landed and _attempted.
-- -----------------------------------------------------
DROP TABLE IF EXISTS `UFC`.`fight_has_fighter` ;

CREATE TABLE IF NOT EXISTS `UFC`.`fight_has_fighter` (
  `fight_id` INT NOT NULL,
  `fighter_id` INT NOT NULL,
  `corner` ENUM('red', 'blue') NULL,
  `result` ENUM('W', 'L', 'D', 'NC') NULL,

  -- Totals table
  `knockdowns` SMALLINT UNSIGNED NULL,
  `sig_str_landed` SMALLINT UNSIGNED NULL,
  `sig_str_attempted` SMALLINT UNSIGNED NULL,
  `total_str_landed` SMALLINT UNSIGNED NULL,
  `total_str_attempted` SMALLINT UNSIGNED NULL,
  `td_landed` SMALLINT UNSIGNED NULL,
  `td_attempted` SMALLINT UNSIGNED NULL,
  `sub_attempts` SMALLINT UNSIGNED NULL,
  `reversals` SMALLINT UNSIGNED NULL,
  `control_time_seconds` SMALLINT UNSIGNED NULL, -- "3:25" -> 205

  -- Significant strikes by target
  `head_landed` SMALLINT UNSIGNED NULL,
  `head_attempted` SMALLINT UNSIGNED NULL,
  `body_landed` SMALLINT UNSIGNED NULL,
  `body_attempted` SMALLINT UNSIGNED NULL,
  `leg_landed` SMALLINT UNSIGNED NULL,
  `leg_attempted` SMALLINT UNSIGNED NULL,

  -- Significant strikes by position
  `distance_landed` SMALLINT UNSIGNED NULL,
  `distance_attempted` SMALLINT UNSIGNED NULL,
  `clinch_landed` SMALLINT UNSIGNED NULL,
  `clinch_attempted` SMALLINT UNSIGNED NULL,
  `ground_landed` SMALLINT UNSIGNED NULL,
  `ground_attempted` SMALLINT UNSIGNED NULL,

  PRIMARY KEY (`fight_id`, `fighter_id`),
  UNIQUE INDEX `fight_corner_UNIQUE` (`fight_id` ASC, `corner` ASC) VISIBLE,
  INDEX `fk_fight_has_fighter_fighter1_idx` (`fighter_id` ASC) VISIBLE,
  INDEX `fk_fight_has_fighter_fight1_idx` (`fight_id` ASC) VISIBLE,
  CONSTRAINT `fk_fight_has_fighter_fight1`
    FOREIGN KEY (`fight_id`)
    REFERENCES `UFC`.`fight` (`fight_id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION,
  CONSTRAINT `fk_fight_has_fighter_fighter1`
    FOREIGN KEY (`fighter_id`)
    REFERENCES `UFC`.`fighter` (`fighter_id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `UFC`.`raw_page`
-- Saved HTML for every scraped page, so parsing never needs the site again.
-- Separate from the other tables because a page is saved BEFORE it's parsed,
-- when its event/fight/fighter row doesn't exist yet.
-- Match a page to its parsed row with (page_type, ufc_id),
-- e.g. page_type 'fight' + ufc_id -> fight.ufc_id.
-- Unique on the pair: an ID only identifies a page together with its type.
-- -----------------------------------------------------
DROP TABLE IF EXISTS `UFC`.`raw_page` ;

CREATE TABLE IF NOT EXISTS `UFC`.`raw_page` (
  `page_id` INT NOT NULL AUTO_INCREMENT,
  `page_type` ENUM('event', 'fight', 'fighter') NOT NULL,
  `ufc_id` CHAR(16) NOT NULL,
  `html` MEDIUMTEXT NOT NULL,                   -- up to 16 MB per page
  `fetched_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`page_id`),
  -- page_type comes first, so this index also covers WHERE page_type = ...
  UNIQUE INDEX `type_id_UNIQUE` (`page_type` ASC, `ufc_id` ASC) VISIBLE)
ENGINE = InnoDB;


SET SQL_MODE=@OLD_SQL_MODE;
SET FOREIGN_KEY_CHECKS=@OLD_FOREIGN_KEY_CHECKS;
SET UNIQUE_CHECKS=@OLD_UNIQUE_CHECKS;
